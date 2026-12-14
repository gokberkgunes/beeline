-- QuestieDB's merged Forever data, as Beeline's generators read it. Run with Lua 5.4 or later: the
-- NPC table has more constants than LuaJIT allows in one chunk.
--   local Q = dofile("tools/questie/lib.lua")(dir)  -- dir: an unpacked QuestieDB release (tools/questie/fetch.sh)
-- Q.quest[id], Q.npc[id], Q.item[id], Q.object[id]: QuestieDB rows (positional; Q.QK, Q.NK, Q.IK, Q.OK name the fields).
-- Q.xp[id] = { level, xp }: the classic table with the trace corrections over it.
local function loadRows(path)
  local chunk = assert(loadfile(path))
  return chunk()
end

-- QuestieDB's support files call QuestieLoader:ImportModule; give them a module table to fill.
local function loadSupport(path, module)
  local env = setmetatable({ QuestieLoader = { ImportModule = function() return module end } }, { __index = _G })
  local chunk = assert(loadfile(path, "t", env))
  chunk()
  return module
end

return function(dir)
  local Q = {}
  local combined = dir .. "/src/corrections/Forever/combined/"
  Q.quest = loadRows(combined .. "foreverQuestDB.lua")
  Q.npc = loadRows(combined .. "foreverNpcDB.lua")
  Q.item = loadRows(combined .. "foreverItemDB.lua")
  Q.object = loadRows(combined .. "foreverObjectDB.lua")
  Q.QK = { name = 1, startedBy = 2, finishedBy = 3, requiredLevel = 4, questLevel = 5, requiredRaces = 6,
    requiredClasses = 7, objectivesText = 8, triggerEnd = 9, objectives = 10, sourceItemId = 11, preQuestGroup = 12,
    preQuestSingle = 13, childQuests = 14, inGroupWith = 15, exclusiveTo = 16, zoneOrSort = 17, requiredSkill = 18,
    requiredMinRep = 19, requiredMaxRep = 20, requiredSourceItems = 21, nextQuestInChain = 22, questFlags = 23,
    specialFlags = 24, parentQuest = 25, reputationReward = 26, breadcrumbForQuestId = 27, breadcrumbs = 28,
    extraObjectives = 29, requiredSpell = 30, requiredSpecialization = 31, requiredMaxLevel = 32,
    availableUntilCompleted = 33, availableStartingWith = 34, requiredRanks = 35, disabledByQuest = 36 }
  Q.NK = { name = 1, minLevelHealth = 2, maxLevelHealth = 3, minLevel = 4, maxLevel = 5, rank = 6, spawns = 7,
    waypoints = 8, zoneID = 9, questStarts = 10, questEnds = 11, factionID = 12, friendlyToFaction = 13, subName = 14,
    npcFlags = 15 }
  -- the XP table: classic values, then what traces of Forever players measured
  local xp = { db = {} }
  local qx = dir .. "/support/Forever/QuestXP/"
  loadSupport(qx .. "xpDB-classic.lua", xp)
  loadSupport(qx .. "xpDB-traces.lua", xp)
  Q.xp = xp.db
  -- QuestieDB area (zone) id -> the game's UI map id: spawns are { [area] = { { x%, y% }... } }
  local zones = { private = {} }
  loadSupport(dir .. "/support/Forever/Zones/areaIdToUiMapId.lua", zones)
  Q.uiMap = assert(load(zones.private.areaIdToUiMapId))()
  return Q
end
