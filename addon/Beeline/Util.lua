-- Small shared helpers.
--   ns.Util.WPos(s)       a step's world position { x, y, instance } (cached per step), or nil (no place, or unknown)
--   ns.Util.ForgetWPos(s) drops that cache for a step whose spot changed
--   ns.Util.MapName(m)    a map's name ("map <id>" when the game has none), in the client's language
--   ns.Util.ZoneEN(m)     a zone map's name as the plans write it (English, on any client): for comparing with a step's zone
--   ns.Util.ZoneShown(m, zone)  the zone's name to show: the game's (the client's language) for a zone map, else zone
--   ns.Util.QuestTitle(q, name)  a quest's title to show: the game's (the client's language) on a client in another
--                         language when it knows it, else name (the plan's)
--   ns.Util.Countless(t)  an objective line without its count ("Young Wolf slain: 3/8" -> "Young Wolf slain")
--   ns.Util.ObjName(t)    the thing an objective line names, in the client's language ("Junger Wolf" from a German
--                         "Junger Wolf getötet: 3/8", by the game's own QUEST_MONSTERS_KILLED); nil when it can't tell
--   ns.Util.PlanRoute()   your plan: the path you return to, else the first main route
--   ns.Util.Plain(v)      v, or nil when it is nil or one of Forever's secret values (hidden from addons)
--   ns.Util.Call(fn, ...) fn's values under pcall (every one), nothing when fn isn't a function or errors
--   ns.Util.PlainCall(fn, ...)  the same with each value through Plain (nil when fn isn't a function or errors)
--   ns.Util.Sub(t, key)   t[key], made an empty table when it isn't one (a saved sub-table)
--   ns.Nope(q)            you said you won't do quest q (its value: true, or how)
local _, ns = ...
local pcall = ns.PCall or pcall -- (a job never pauses under it: Core.lua)
local Util = {}
ns.Util = Util
local HBD = LibStub("HereBeDragons-2.0")

local worldOf = setmetatable({}, { __mode = "k" })
function Util.WPos(s)
  if not (s and s.m and s.x and s.y) or s.unknown then return nil end -- (an unknown step's spot is only its place in the order)
  local w = worldOf[s]
  if w == nil then local x, y, inst = HBD:GetWorldCoordinatesFromZone(s.x, s.y, s.m); w = x and { x, y, inst } or false; worldOf[s] = w end
  return w or nil
end
-- (a step whose spot changed, e.g. a learned pier: recompute its WPos)
function Util.ForgetWPos(s) worldOf[s] = nil end

-- (names cached per map, reset when tests swap the lookup function)
local nameOf, nameFn = {}, nil
function Util.MapName(m)
  local fn = C_Map and C_Map.GetMapInfo
  if fn ~= nameFn then nameOf, nameFn = {}, fn end
  local n = m ~= nil and nameOf[m]
  if n then return n end
  local i = fn and fn(m)
  if i and i.name then if m ~= nil then nameOf[m] = i.name end; return i.name end
  return "map " .. tostring(m)
end

-- The zones' names as the plans write them (QuestieDB's conversion: qdb/conversion.json's target_name, the names every
-- plan's zone = uses): a step's zone is compared with where you stand by these, never by the game's name for the map -
-- on a German client the game says "Wald von Elwynn" and no step's zone matched it
Util.ZONE_EN = {
  [1411] = "Durotar", [1412] = "Mulgore", [1413] = "The Barrens", [1416] = "Alterac Mountains", [1417] = "Arathi Highlands",
  [1418] = "Badlands", [1419] = "Blasted Lands", [1420] = "Tirisfal Glades", [1421] = "Silverpine Forest", [1422] = "Western Plaguelands",
  [1423] = "Eastern Plaguelands", [1424] = "Hillsbrad Foothills", [1425] = "The Hinterlands", [1426] = "Dun Morogh", [1427] = "Searing Gorge",
  [1428] = "Burning Steppes", [1429] = "Elwynn Forest", [1430] = "Deadwind Pass", [1431] = "Duskwood", [1432] = "Loch Modan",
  [1433] = "Redridge Mountains", [1434] = "Stranglethorn Vale", [1435] = "Swamp of Sorrows", [1436] = "Westfall", [1437] = "Wetlands",
  [1438] = "Teldrassil", [1439] = "Darkshore", [1440] = "Ashenvale", [1441] = "Thousand Needles", [1442] = "Stonetalon Mountains",
  [1443] = "Desolace", [1444] = "Feralas", [1445] = "Dustwallow Marsh", [1446] = "Tanaris", [1447] = "Azshara",
  [1448] = "Felwood", [1449] = "Un'Goro Crater", [1450] = "Moonglade", [1451] = "Silithus", [1452] = "Winterspring",
  [1453] = "Stormwind City", [1454] = "Orgrimmar", [1455] = "Ironforge", [1456] = "Thunder Bluff", [1457] = "Darnassus",
  [1458] = "Undercity", [1459] = "Alterac Valley", [1460] = "Warsong Gulch", [1461] = "Arathi Basin", [2482] = "Mount Hyjal",
  [2521] = "Zephras Isle", [2548] = "Riverglades", [2652] = "Shen'dralas",
}
function Util.ZoneEN(m)
  if m == nil then return nil end
  if ns.ENGLISH then return Util.MapName(m) end -- (the game's names are these)
  return Util.ZONE_EN[m] or Util.MapName(m)
end
-- the name to show for a step's zone: the game's own for a zone we know by number (a German client reads "Wald von
-- Elwynn"), the plan's words otherwise. An English client shows the plan's words, as always.
function Util.ZoneShown(m, zone)
  if ns.ENGLISH or not (m and Util.ZONE_EN[m]) or (zone and not Util.ZONE_EN[m]:find(zone, 1, true)) then return zone or (m and Util.MapName(m)) end
  return Util.MapName(m)
end

-- (titles cached per quest: a title never changes; one the game doesn't know yet is asked again next time)
local titleOf = {}
function Util.QuestTitle(q, name)
  if ns.ENGLISH or not q then return name end
  local t = titleOf[q]
  if t then return t end
  local fn = C_QuestLog and C_QuestLog.GetTitleForQuestID
  if fn then
    local ok, v = pcall(fn, q)
    if ok and Util.Plain(v) and type(v) == "string" and v ~= "" then titleOf[q] = v; return v end
  end
  return name
end
-- (a count at the end: "...: 3/8", or "...：3/8" with the full-width colon of a Chinese client; or one in front)
local WIDE_COLON = "\239\188\154"
function Util.Countless(t)
  if type(t) ~= "string" then return t end
  t = t:gsub(WIDE_COLON .. "%s*%d+%s*/%s*%d+%s*$", ""):gsub(":%s*%d+%s*/%s*%d+%s*$", ""):gsub("^%s*%d+%s*/%s*%d+%s*", "")
  return t
end
-- the game's own kill and item lines, in the client's language ("%s slain: %d/%d", "%s: %d/%d"), as patterns that
-- capture the name
local namePats
local function toPattern(fmt)
  if type(fmt) ~= "string" or not fmt:find("%%") then return nil end
  local out, i = { "^" }, 1
  while i <= #fmt do
    local a, b, spec = fmt:find("^%%%d?%$?([sd])", i)
    if a then
      out[#out + 1] = spec == "s" and "(.-)" or "%d+"; i = b + 1
    else
      local c = fmt:sub(i, i)
      out[#out + 1] = c:find("[%(%)%.%%%+%-%*%?%[%]%^%$]") and ("%" .. c) or c; i = i + 1
    end
  end
  out[#out + 1] = "$"
  return table.concat(out)
end
Util._toPattern = toPattern -- (tests)
function Util.ObjName(t)
  if type(t) ~= "string" or t == "" then return nil end
  if not namePats then
    namePats = {}
    for _, g in ipairs({ "QUEST_MONSTERS_KILLED", "QUEST_ITEMS_NEEDED", "QUEST_OBJECTS_FOUND" }) do
      local p = toPattern(_G[g]); if p then namePats[#namePats + 1] = p end
    end
  end
  for _, p in ipairs(namePats) do local n = t:match(p); if n and n ~= "" then return n end end
  return nil
end
function Util.ForgetNames() namePats = nil; titleOf = {} end -- (tests: another client's words)

function Util.PlanRoute()
  return (ns.ResolvePath and ns.ResolvePath(ns.char and ns.char.returnTo)) or (ns.MainRoutes and ns.MainRoutes()[1])
end

-- (and a quest the game no longer offers, by QuestieDB: QuestData.lua QUEST_GONE - the built-in plans still had the
-- Hinterlands and Feralas Missions, whose givers have nothing on Forever. One you already hold stays yours)
function ns.Nope(q)
  if not q then return nil end
  if ns.char and ns.char.nope and ns.char.nope[q] then return ns.char.nope[q] end
  if ns.QUEST_GONE and ns.QUEST_GONE[q] and not (ns.State and ns.State.OnQuest and ns.State.OnQuest(q)) then return true end
  return nil
end

-- a route title or its legs ("Durotar > The Barrens", "Darkshore - Ashenvale"; a title saved before 3.8.1 has a
-- middle dot) -> the zones split by ">": gmatch("[^>]+") over it
function Util.Legs(t)
  return (tostring(t or ""):gsub("\194\183", ">"):gsub(" %- ", ">"))
end
function Util.Plain(v)
  if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
  return v
end
local Plain = Util.Plain
local function pass(ok, ...) if ok then return ... end end
function Util.Call(fn, ...) if type(fn) == "function" then return pass(pcall(fn, ...)) end end
-- (each value in turn: no table per call)
local function plainN(n, v, ...)
  if n <= 1 then return Plain(v) end
  return Plain(v), plainN(n - 1, ...)
end
local function plainPass(ok, ...)
  if not ok then return nil end
  local n = select("#", ...)
  if n == 0 then return end
  return plainN(n, ...)
end
function Util.PlainCall(fn, ...)
  if type(fn) ~= "function" then return nil end
  return plainPass(pcall(fn, ...))
end
function Util.Sub(t, key)
  local v = t[key]
  if type(v) ~= "table" then v = {}; t[key] = v end
  return v
end
