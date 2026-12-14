-- Search for the inn binds a plan is faster without. Run from the repository root:
--   luajit tools/simulator/binds.lua PLAN [seeds] [jobs]
-- Each measure is a full 1-60 run (tools/simulate.lua --nobind: the plan without those bind steps), averaged over
-- --jitter seeds. 1. Baseline. 2. Each bind dropped alone. 3. Greedy: drop the best singles one at a time, kept only
-- when the whole set gets faster (by MIN_GAIN on the mean) and every seed still reaches 60. 4. Undo any drop the set is
-- faster without. 5. The final set on seeds the search never saw. Prints the binds to keep and to drop, by innkeeper and
-- the plan's level there. Environment: LUA (default luajit), KEEP=dir to keep every run's output.
local plan = assert(arg[1], "usage: binds.lua PLAN [seeds] [jobs]")
local SEEDS = tonumber(arg[2]) or 4
local JOBS = tonumber(arg[3]) or 8
local LUA = os.getenv("LUA") or "luajit"
local dir = os.getenv("KEEP") or os.tmpname() .. ".binds"
os.execute("mkdir -p '" .. dir .. "'")
local MIN_GAIN = 60

-- the plan's binds, in route order
local race, class = plan:match("^(%a+)%-(%a+)$")
dofile("addon/Beeline_Starter_" .. race .. "_" .. class .. "/Plan.lua")
BeelineStarter[plan]()
local binds = {}
for i, s in ipairs(BeelineRoutes[1].steps) do
  if s.k == "bind" then binds[#binds + 1] = { n = #binds + 1, at = i, npc = s.npc or s.bind or "?", zone = s.zone or "?", lvl = s.lvl } end
end

local runs = 0
local function key(set) local t = {} for k, v in ipairs(set) do t[k] = v end table.sort(t) return table.concat(t, ",") end
local function measure(sets, seeds)
  local jobs, f = {}, assert(io.open(dir .. "/jobs", "w"))
  for s, set in ipairs(sets) do
    for _, seed in ipairs(seeds) do
      runs = runs + 1
      local j = { s = s, out = string.format("%s/r%d_%d", dir, runs, seed) }
      jobs[#jobs + 1] = j
      f:write(string.format("%s tools/simulate.lua --plan %s --to 60 --assume --quiet --jitter %d%s > %s 2>&1\n", LUA, plan, seed,
        #set > 0 and (" --nobind " .. key(set)) or "", j.out))
    end
  end
  f:close()
  os.execute(string.format("xargs -P %d -I{} sh -c '{}' < '%s'", JOBS, dir .. "/jobs"))
  -- (a run that died without a word - it happens under load, rarely - runs again, at most twice)
  for _ = 1, 2 do
    local again = {}
    for _, j in ipairs(jobs) do
      local h = io.open(j.out); local text = h and h:read("*a") or ""; if h then h:close() end
      if not text:find("result=") then again[#again + 1] = j end
    end
    if #again == 0 then break end
    local lines = {}
    for line in io.lines(dir .. "/jobs") do lines[line:match("> (%S+) 2>&1$")] = line end
    local g = assert(io.open(dir .. "/again", "w"))
    for _, j in ipairs(again) do g:write(lines[j.out], "\n") end
    g:close()
    io.stderr:write(#again .. " runs ended without a result: again\n")
    os.execute(string.format("xargs -P %d -I{} sh -c '{}' < '%s'", JOBS, dir .. "/again"))
  end
  local sum, bad = {}, {}
  for _, j in ipairs(jobs) do
    local h = io.open(j.out); local text = h and h:read("*a") or ""; if h then h:close() end
    if not text:find("result=capped") then bad[j.s] = true end
    sum[j.s] = (sum[j.s] or 0) + (tonumber(text:match("elapsed=(%d+)s")) or math.huge)
  end
  local out = {}
  for s = 1, #sets do out[s] = bad[s] and math.huge or sum[s] / #seeds end
  return out
end
local seeds, holdout = {}, {}
for n = 1, SEEDS do seeds[n] = n; holdout[n] = 100 + n end
local function h(sec) return sec == math.huge and "  blocked" or string.format("%7.2fh", sec / 3600) end
local function name(b) return string.format("#%-2d L%-2s %-26s %s", b.n, tostring(b.lvl), b.npc, b.zone) end

local B = measure({ {} }, seeds)[1]
print(string.format("%s: %d binds, baseline %s (mean of %d seeds)", plan, #binds, h(B), SEEDS))
local sets = {}
for k, b in ipairs(binds) do sets[k] = { b.n } end
local single = measure(sets, seeds)
for k, b in ipairs(binds) do b.gain = B - single[k] end
local order = {}
for k, b in ipairs(binds) do order[k] = b end
table.sort(order, function(a, b) return a.gain > b.gain end)
for _, b in ipairs(order) do print(string.format("  drop alone %s %+7.0fs", name(b), -b.gain)) end
local set, cur = {}, B
for _, b in ipairs(order) do
  if b.gain <= MIN_GAIN then break end
  local trial = {}
  for k, v in ipairs(set) do trial[k] = v end
  trial[#trial + 1] = b.n
  local m = measure({ trial }, seeds)[1]
  local ok = m < cur - MIN_GAIN
  print(string.format("  try drop %s -> %s %s", name(b), h(m), ok and "kept" or "no"))
  if ok then set, cur = trial, m end
end
local changed = true
while changed and #set > 1 do
  changed = false
  local without = {}
  for k = 1, #set do
    local t = {}
    for j, v in ipairs(set) do if j ~= k then t[#t + 1] = v end end
    without[k] = t
  end
  local m = measure(without, seeds)
  local best, at = cur, nil
  for k = 1, #set do if m[k] < best - MIN_GAIN then best, at = m[k], k end end
  if at then print(string.format("  undo drop #%d -> %s", set[at], h(best))); set, cur, changed = without[at], best, true end
end
local check = measure({ {}, set }, holdout)
print(string.format("search: %s -> %s dropping %d of %d binds (%+.1f%%)", h(B), h(cur), #set, #binds, 100 * (cur / B - 1)))
print(string.format("held-out seeds: %s -> %s (%+.2fh)", h(check[1]), h(check[2]), (check[2] - check[1]) / 3600))
local dropped = {}
for _, n in ipairs(set) do dropped[n] = true end
for _, b in ipairs(binds) do print(string.format("  %s %s", dropped[b.n] and "drop" or "keep", name(b))) end
print("nobind=" .. key(set))
print(string.format("%d runs; outputs in %s", runs, dir))
