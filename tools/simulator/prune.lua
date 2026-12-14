-- Search for the quest set a plan is fastest with. Run from the repository root:
--   luajit tools/simulator/prune.lua PLAN [candidates] [seeds] [jobs] [skip|add|both]
-- A move is a quest the player skips (--skip: Skip on its pick-up, the engine cuts its chain too)
-- or a quest the main route leaves out that is put back from the plan's zone routes (--add).
-- Every measure is a full 1-60 run of tools/simulate.lua, averaged over several --jitter seeds:
-- one run is one draw of a route that hangs on small time differences.
--   1. Baseline, and each quest's own time and XP (--quests).
--   2. Candidates: to skip, the quests that pay least for their time, scored against the XP a
--      level needs there (early quests pay little XP but a level needs little too); to add, every
--      left-out quest with a main-route visit near its level.
--   3. Each move alone. 4. Greedy: take the best singles one at a time, kept only when the set as
--      a whole gets faster and every seed still reaches 60. 5. Undo any move the set is faster
--      without. 6. Check the final set on seeds the search never saw.
-- Environment: LUA (default luajit), KEEP=dir to keep every run's output.
-- In a set, q > 0 skips quest q and q < 0 adds quest -q.
local plan = assert(arg[1], "usage: prune.lua PLAN [candidates] [seeds] [jobs] [skip|add|both]")
local CANDIDATES = tonumber(arg[2]) or 100
local SEEDS = tonumber(arg[3]) or 4
local JOBS = tonumber(arg[4]) or 8
local MODE = arg[5] or "both"
local LUA = os.getenv("LUA") or "luajit"
local dir = os.getenv("KEEP") or os.tmpname() .. ".prune"
os.execute("mkdir -p '" .. dir .. "'")
local MIN_GAIN = 60 -- seconds: a set must beat the current one by this much on the seed mean

local function ids(set, sign)
  local t = {}
  for _, q in ipairs(set) do if q * sign > 0 then t[#t + 1] = q * sign end end
  table.sort(t)
  return table.concat(t, ",")
end
local function key(set)
  local sk, ad = ids(set, 1), ids(set, -1)
  return (sk ~= "" and "skip=" .. sk or "") .. (sk ~= "" and ad ~= "" and " " or "") .. (ad ~= "" and "add=" .. ad or "")
end
local function args(set)
  local sk, ad = ids(set, 1), ids(set, -1)
  return (sk ~= "" and " --skip " .. sk or "") .. (ad ~= "" and " --add " .. ad or "")
end
local function move(q) return q > 0 and string.format("skip %6d", q) or string.format("add  %6d", -q) end
local runs = 0
-- Run every (set, seed) pair in parallel; returns per job {elapsed, capped}.
local function batch(jobs)
  local list = dir .. "/jobs"
  local f = assert(io.open(list, "w"))
  for n, j in ipairs(jobs) do
    j.out = string.format("%s/r%d_%d", dir, runs + n, j.seed)
    local skip = args(j.set)
    local extra = j.extra or ""
    f:write(string.format("%s tools/simulate.lua --plan %s --to 60 --assume --quiet --jitter %d%s%s > %s 2>&1\n",
      LUA, plan, j.seed, skip, extra, j.out))
  end
  f:close()
  runs = runs + #jobs
  os.execute(string.format("xargs -P %d -I{} sh -c '{}' < '%s'", JOBS, list))
  -- (a run that died without a word - it happens under load, rarely - runs again, at most twice)
  for _ = 1, 2 do
    local lines, again = {}, {}
    for line in io.lines(list) do lines[line:match("> (%S+) 2>&1$")] = line end
    for _, j in ipairs(jobs) do
      local h = io.open(j.out); local text = h and h:read("*a") or ""; if h then h:close() end
      if not text:find("result=") then again[#again + 1] = lines[j.out] end
    end
    if #again == 0 then break end
    local g = assert(io.open(dir .. "/again", "w"))
    g:write(table.concat(again, "\n"), "\n")
    g:close()
    io.stderr:write(#again .. " runs ended without a result: again\n")
    os.execute(string.format("xargs -P %d -I{} sh -c '{}' < '%s'", JOBS, dir .. "/again"))
  end
  for _, j in ipairs(jobs) do
    local h = io.open(j.out); local text = h and h:read("*a") or ""; if h then h:close() end
    j.capped = text:find("\nresult=capped") ~= nil or text:find("^result=capped") ~= nil
    j.elapsed = tonumber(text:match("elapsed=(%d+)s")) or math.huge
    j.text = text
  end
  return jobs
end
-- Mean elapsed of each set over the given seeds; math.huge when any seed misses 60.
local function measure(sets, seeds)
  local jobs = {}
  for s, set in ipairs(sets) do for _, seed in ipairs(seeds) do jobs[#jobs + 1] = { set = set, seed = seed, s = s } end end
  batch(jobs)
  local sum, bad = {}, {}
  for _, j in ipairs(jobs) do
    sum[j.s] = (sum[j.s] or 0) + j.elapsed
    if not j.capped then bad[j.s] = true end
  end
  local out = {}
  for s = 1, #sets do out[s] = bad[s] and math.huge or sum[s] / #seeds end
  return out, jobs
end
local seeds, holdout = {}, {}
for n = 1, SEEDS do seeds[n] = n; holdout[n] = 100 + n end
local function h(sec) return sec == math.huge and "  blocked" or string.format("%8.2fh", sec / 3600) end

-- 1. baseline and per-quest accounting (seed 1 carries --quests)
local base, jobs = measure({ {} }, seeds)
local B = base[1]
print(string.format("%s baseline %s (mean of %d seeds)", plan, h(B), SEEDS))
local quests = {}
-- XP needed per level, for the scoring
local need = {}
do
  -- the table's line in QuestData.lua, without loading the whole quest database
  for line in io.lines("addon/Beeline/QuestData.lua") do
    local t = line:match("^ns%.XP_TO_LEVEL = {(.*)}")
    if t then for v in t:gmatch("%d+") do need[#need + 1] = tonumber(v) end break end
  end
end
local acc = batch({ { set = {}, seed = 1, extra = " --quests 100000" } })[1].text
for q, rate, time, xp, level, zone, name in acc:gmatch("\nQ%s+(%d+)%s+(%d+) XP/h%s+(%d+)s%s+(%d+) XP L(%d+)%s+(.-)%s+| ([^\n]*)") do
  q, time, xp, level = tonumber(q), tonumber(time), tonumber(xp), tonumber(level)
  -- level-fractions per hour: what the quest's time buys, relative to the size of a level there
  local per = need[level] and (xp / need[level]) / (time / 3600) or (xp / time)
  -- (a quest with no bundled reward reads 0 XP here but pays in the game: never a candidate)
  if not name:find("(no reward data)", 1, true) then quests[#quests + 1] = { q = q, time = time, xp = xp, level = level, zone = zone, name = name, score = per } end
end
table.sort(quests, function(a, b) return a.score < b.score end)
local cands = {}
if MODE ~= "add" then for n = 1, math.min(CANDIDATES, #quests) do cands[n] = quests[n] end end
print(string.format("%d quests timed; %d to skip (lowest level-share per hour)", #quests, #cands))
if MODE ~= "skip" then
  -- left-out quests with zone-route steps; world.lua refuses one the main route never visits near its level
  local race, class = plan:match("^(%a+)%-(%a+)$")
  dofile("addon/Beeline_Starter_" .. race .. "_" .. class .. "/Plan.lua")
  BeelineStarter[plan]()
  local onMain, seen, adds = {}, {}, 0
  for _, s in ipairs(BeelineRoutes[1].steps) do if s.q then onMain[s.q] = true end end
  for r = 2, #BeelineRoutes do
    local R = BeelineRoutes[r]
    for _, s in ipairs(R.zoneRoute and R.steps or {}) do
      if s.k == "accept" and s.q and not onMain[s.q] and not seen[s.q] then
        seen[s.q] = true
        local h = io.popen(string.format("%s tools/simulate.lua --plan %s --steps 1 --assume --quiet --add %d 2>&1", LUA, plan, s.q))
        local text = h:read("*a"); h:close()
        if text:find("\nresult=") or text:find("^result=") then
          cands[#cands + 1] = { q = -s.q, level = tonumber(s.level) or 0, zone = s.zone or "?", name = s.name or "" }
          adds = adds + 1
        end
      end
    end
  end
  print(string.format("%d left-out quests to add (a main-route visit near their level)", adds))
end

-- 3. singles
local sets = {}
for n, c in ipairs(cands) do sets[n] = { c.q } end
print(string.format("singles: %d moves x %d seeds", #cands, SEEDS))
local single = measure(sets, seeds)
for n, c in ipairs(cands) do c.gain = B - single[n] end
table.sort(cands, function(a, b) return a.gain > b.gain end)
local positive = 0
for _, c in ipairs(cands) do if c.gain > MIN_GAIN then positive = positive + 1 end end
print(string.format("singles: %d of %d save more than %ds alone", positive, #cands, MIN_GAIN))
for n = 1, math.min(15, #cands) do
  local c = cands[n]
  print(string.format("  %s %+7.0fs  L%-2d %-18s %s", move(c.q), -c.gain, c.level, c.zone, c.name))
end

-- 4. greedy additions
local set, cur = {}, B
for _, c in ipairs(cands) do
  if c.gain <= MIN_GAIN then break end
  local trial = {}
  for n, q in ipairs(set) do trial[n] = q end
  trial[#trial + 1] = c.q
  local m = measure({ trial }, seeds)[1]
  local ok = m < cur - MIN_GAIN
  print(string.format("  try %s -> %s %s", move(c.q), h(m), ok and "kept" or "no"))
  if ok then set, cur = trial, m end
end
-- 5. removals: is the set faster without any one member?
local changed = true
while changed and #set > 1 do
  changed = false
  local without = {}
  for n = 1, #set do
    local t = {}
    for k, q in ipairs(set) do if k ~= n then t[#t + 1] = q end end
    without[n] = t
  end
  local m = measure(without, seeds)
  local best, at = cur, nil
  for n = 1, #set do if m[n] < best - MIN_GAIN then best, at = m[n], n end end
  if at then
    print(string.format("  undo %s -> %s", move(set[at]), h(best)))
    set, cur, changed = without[at], best, true
  end
end
-- 6. held-out seeds
local check = measure({ {}, set }, holdout)
print(string.format("search: %s -> %s with %d moves (%+.1f%%)", h(B), h(cur), #set, 100 * (cur / B - 1)))
print(string.format("held-out seeds: %s -> %s (%+.2fh, %+.1f%%)", h(check[1]), h(check[2]),
  (check[2] - check[1]) / 3600, 100 * (check[2] / check[1] - 1)))
print("set: " .. key(set))
print(string.format("%d runs; outputs in %s", runs, dir))
