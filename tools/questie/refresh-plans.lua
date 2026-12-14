-- Move the built-in plans' quest givers and hand-ins to where a newer QuestieDB has them. Run with Lua 5.4 or later:
--   lua5.4 tools/questie/refresh-plans.lua OLD NEW [plan files...]   (default: every addon/Beeline_Starter_*/Plan.lua)
-- OLD and NEW are unpacked QuestieDB releases with their Forever export (tools/questie/fetch.sh); OLD is the one the
-- plans were built on. A pick-up or hand-in step that stands on one of OLD's spawns of the quest's giver (or ender:
-- an NPC or an object) moves to that NPC's nearest spawn in NEW on the same map. A step at a spot of its own (the
-- planner's choice, a patrol) is left alone. The order of the plan, its quests and its times do not change: that is
-- the planner's work. A step that moves more than MOVE_PATH (in map units) loses its walking line (wp), which led to
-- the old spot; the addon draws the line itself then. Both kinds are listed.
local OLD_DIR, NEW_DIR = assert(arg[1], "usage: refresh-plans.lua OLD NEW [Plan.lua...]"), assert(arg[2], "need NEW")
local OLD, NEW = dofile("tools/questie/lib.lua")(OLD_DIR), dofile("tools/questie/lib.lua")(NEW_DIR)
local EXACT = 0.0002   -- a step this close to a spawn stands on it (QuestieDB has two decimals of a percent)
local MOVE_PATH = 0.003 -- farther than this, the step's walking line no longer reaches it
local files = {}
for n = 3, #arg do files[#files + 1] = arg[n] end
if #files == 0 then
  local h = io.popen("ls addon/Beeline_Starter_*/Plan.lua")
  for f in h:lines() do files[#files + 1] = f end
  h:close()
end
local function tag(dir)
  local f = io.open(dir .. "/QuestieDB.toc") or io.open(dir .. "/QuestieDB_Forever.toc")
  local v = f and f:read("a"):match("## Version: *v?([%d%.]+)")
  if f then f:close() end
  return v or dir:match("v?(%d+%.%d+%.%d+)") or "?"
end
local NEW_TAG = tag(NEW_DIR)

local function spots(Q, kind, id)
  local row = (kind == "npc" and Q.npc or Q.object)[id]
  local out = {}
  local sp = row and row[kind == "npc" and 7 or 4]
  for area, list in pairs(sp or {}) do
    local m = Q.uiMap[area]
    for _, c in ipairs(list) do if m and c[1] and c[1] >= 0 then out[#out + 1] = { m = m, x = c[1] / 100, y = c[2] / 100 } end end
  end
  return out
end
local function who(Q, q, field)
  local r = Q.quest[q]
  local f = r and r[field]
  local out = {}
  if f then
    for _, id in ipairs(f[1] or {}) do out[#out + 1] = { "npc", id } end
    for _, id in ipairs(f[2] or {}) do out[#out + 1] = { "object", id } end
  end
  return out
end
local function nearest(p, list)
  local best, bd
  for _, s in ipairs(list) do
    if s.m == p.m then
      local d = math.max(math.abs(s.x - p.x), math.abs(s.y - p.y))
      if not bd or d < bd then best, bd = s, d end
    end
  end
  return best, bd
end

local totals = { steps = 0, onSpawn = 0, moved = 0, rerouted = 0, gone = 0 }
local seen = {}
for _, path in ipairs(files) do
  local f = assert(io.open(path)); local text = f:read("a"); f:close()
  local moved = 0
  text = text:gsub('{ k = "(%a+)"([^{}]*)}', function(k, rest)
    if k ~= "accept" and k ~= "turnin" then return nil end
    local q = tonumber(rest:match(", q = (%d+),"))
    local m, x, y = rest:match(", m = (%d+), x = ([%d%.]+), y = ([%d%.]+)")
    if not (q and m) then return nil end
    totals.steps = totals.steps + 1
    local p = { m = tonumber(m), x = tonumber(x), y = tonumber(y) }
    for _, w in ipairs(who(OLD, q, k == "accept" and 2 or 3)) do
      local old, d = nearest(p, spots(OLD, w[1], w[2]))
      if old and d <= EXACT then
        totals.onSpawn = totals.onSpawn + 1
        local new, nd = nearest(old, spots(NEW, w[1], w[2]))
        if not new then
          local key = path .. q .. k
          if not seen[key] then seen[key] = true; totals.gone = totals.gone + 1
            print(string.format("GONE  %s %s q=%d: QuestieDB %s no longer has this %s on map %d", path:match("Starter_([%w_]+)"), k, q, NEW_TAG, w[1], p.m)) end
          return nil
        end
        if nd <= EXACT then return nil end
        local nx, ny = string.format("%.4f", new.x), string.format("%.4f", new.y)
        local out = rest:gsub(", m = %d+, x = [%d%.]+, y = [%d%.]+", ", m = " .. m .. ", x = " .. nx .. ", y = " .. ny, 1)
        local far = math.max(math.abs(new.x - p.x), math.abs(new.y - p.y)) > MOVE_PATH
        if far then out = out:gsub(', wp = "[^"]*"', ""); totals.rerouted = totals.rerouted + 1 end
        totals.moved = totals.moved + 1
        moved = moved + 1
        print(string.format("MOVE  %s %s q=%d %s,%s -> %s,%s%s", path:match("Starter_([%w_]+)"), k, q, x, y, nx, ny,
          far and " (walking line dropped)" or ""))
        return '{ k = "' .. k .. '"' .. out .. "}"
      end
    end
    return nil
  end)
  if moved > 0 then
    -- the stamp the route list and /bee report show
    text = text:gsub('(BeelineStarterStamp%["[%w%-]+"%] = "[^"]*)"', function(s)
      return s:gsub(" %- givers refreshed to QuestieDB [%d%.]+", "") .. " - givers refreshed to QuestieDB " .. NEW_TAG .. '"'
    end, 1)
    f = assert(io.open(path, "w")); f:write(text); f:close()
  end
end
print(string.format("%d pick-up and hand-in steps; %d on a QuestieDB spawn; %d moved (%d lost their walking line); %d givers gone",
  totals.steps, totals.onSpawn, totals.moved, totals.rerouted, totals.gone))
