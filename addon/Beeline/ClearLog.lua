-- Level 60: "Finish what's left" (was "Clear my log"). At 60 the plan is done (Engine.Capped) and the card asks "What now?". Finishing routes
-- the quests you HOLD - from the game's quest log, not the plan, so a random quest no plan has counts too - and gives
-- advice on the ones not worth it ("Drop these"). The user, 2026-12-03: "What we do want is to drop bad quests. Keep
-- things that are worth doing." "At 60 you're bored": no time anywhere on these screens, counts and places only.
--
--   - ClearLog.Build(): the quests in your log, each with its places and a verdict, worked out once per log change (or a
--     Keep / Drop) and remembered by a signature - never per frame.
--   - Places: the game first (the quest's objective lines, by index; the game's map marker moves an objective's stop -
--     Spots.lua does that for every objective step of the route, these too; C_QuestLog.GetNextWaypoint for a quest the
--     data has no place for), then our data: the plan's own steps of the quest on any route of the plan, the hand-in
--     spots (BeelineEnders), the side, item-started and elite quests' tables.
--   - Verdict: reward against effort (ClearLog.Judge). Bad quests are not routed unless you Keep them; Drop takes one
--     off the advice and asks, as the elite skip does, whether to remove it from your log too (the game's abandon).
--   - The route: stops appended to your plan's steps (s.clearLog), every other step done while you clear
--     (Engine statusRaw, Engine.finishNow); ordered near before far, a zone at a time (ClearLog.Order) and then step by
--     step by the live solve (Next / Horizon) as always - flights and your hearthstone are its own. Worked out again
--     from what is still in your log: leaving and coming back is safe.
-- ns.char.clearLog (on), clearKeep / clearDrop ({ [quest] = true }), per character. ns.char.finish60 (3.9 and before:
-- "Finish my quests") becomes clearLog at login.
local _, ns = ...
local pcall = ns.PCall or pcall -- (a job never pauses under it: Core.lua)
local ClearLog = {}
ns.ClearLog = ClearLog
local HBD = LibStub and LibStub("HereBeDragons-2.0", true)

-- The thresholds of the verdict. Tested in clearlog_test.lua; change them there too.
-- Gold that makes a quest worth a trip of its own at 60 (copper): two gold. Below it, gold alone doesn't pay for a
-- detour (a quest on the way is done anyway).
ClearLog.GOLD_GOOD = 20000
-- At 60 a quest's XP is paid as money. Our data's XP only stands in when the game gives no reward money figure at all:
-- copper per XP point, the Classic rate (6 copper; unverified on Forever).
ClearLog.XP_COPPER = 6
-- A zone is "far" when its quests are this many yards (straight, world) from you and from every other quest you'd do -
-- or on another continent. The only quest in a far zone is a trip for one quest.
ClearLog.FAR_YD = 2500
-- Follow-up quests still to come (the plan's BeelineUnlocks, the longest chain on) for "the start of a long chain".
ClearLog.CHAIN_LONG = 3
-- Reputations worth having at 60 (faction IDs, the game's: names come from GetFactionInfoByID in your language):
-- Argent Dawn, Timbermaw Hold, Cenarion Circle, Thorium Brotherhood, Hydraxian Waterlords, Zandalar Tribe, Brood of
-- Nozdormu.
ClearLog.USEFUL_REP = { [529] = true, [576] = true, [609] = true, [59] = true, [749] = true, [270] = true, [910] = true }
-- The order: another continent counts as this many yards away (a boat or a portal, and the flights at the far end).
ClearLog.CROSS_YD = 8000

local function level() return (UnitLevel and UnitLevel("player")) or 1 end
local function store(k) local c = ns.char; if not c then return {} end c[k] = c[k] or {}; return c[k] end
function ClearLog.Kept(q) local t = ns.char and ns.char.clearKeep; return t ~= nil and t[q] == true end
function ClearLog.Dropped(q) local t = ns.char and ns.char.clearDrop; return t ~= nil and t[q] == true end

----------------------------------------------------------------------------------------------------------------
-- The game: the log's rows (titles, the zone headers above them, the group tags) and a quest's rewards
----------------------------------------------------------------------------------------------------------------
local function call(fn, ...) if type(fn) ~= "function" then return nil end local r = { pcall(fn, ...) }; if not r[1] then return nil end return unpack(r, 2) end
-- -> { [quest] = { title, header, group = true (an elite / group quest), tag = "dungeon" | "raid" | nil, row } }
function ClearLog.ReadLog()
  local out = {}
  local n = call((C_QuestLog and C_QuestLog.GetNumQuestLogEntries) or GetNumQuestLogEntries)
  if type(n) ~= "number" then return out end
  local header
  for i = 1, n do
    local title, isHeader, q, group
    if C_QuestLog and C_QuestLog.GetInfo then
      local info = call(C_QuestLog.GetInfo, i)
      if info then title, isHeader, q, group = info.title, info.isHeader, info.questID, info.suggestedGroup end
    elseif GetQuestLogTitle then
      local t, _, g, h, _, _, _, id = call(GetQuestLogTitle, i)
      title, isHeader, q, group = t, h, id, g
    end
    if isHeader then header = title
    elseif type(q) == "number" and q > 0 then
      local tag
      local tagID = call(GetQuestTagInfo, q)
      if type(tagID) == "table" then tagID = tagID.tagID end
      if tagID == 81 then tag = "dungeon" elseif tagID == 62 then tag = "raid" end
      out[q] = { title = title, header = header, group = (tonumber(group) or 0) > 1 or tagID == 1 or nil, tag = tag, row = i }
    end
  end
  return out
end
-- the game's word for a quest: its title in your language (the log's row, the API), else our data's English name
local function dataName(q)
  local e = BeelineEnders and BeelineEnders[q]
  if e and e.name then return e.name end
  local t = (ns.SIDE_QUESTS and ns.SIDE_QUESTS[q]) or (ns.ITEM_QUESTS and ns.ITEM_QUESTS[q])
  if t and t.n then return t.n end
  local el = ns.ELITE_QUESTS and ns.ELITE_QUESTS[q]
  return el and el[1] or nil
end
function ClearLog.Title(q, row)
  if row and row.title and row.title ~= "" then return row.title end
  local t = call(C_QuestLog and C_QuestLog.GetTitleForQuestID, q)
  if type(t) == "string" and t ~= "" then return t end
  return dataName(q) or ("quest " .. q)
end

-- equipment: an item reward that beats what you wear in its slot (armor you can wear, a ring, a neck, a trinket, a
-- cloak). Weapons aren't judged (the game doesn't say what you'd use). By item level, the game's figure.
local SLOTS = { INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
  INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
  INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 } }
-- the heaviest armor a class wears at 60 (item subclass: 1 cloth, 2 leather, 3 mail, 4 plate)
local ARMOR = { WARRIOR = 4, PALADIN = 4, HUNTER = 3, SHAMAN = 3, ROGUE = 2, DRUID = 2 }
-- -> true, false (not an upgrade), or nil (the game hasn't the item's details yet)
function ClearLog.Upgrade(link)
  if not link then return false end
  local _, _, _, ilvl, req, _, _, _, loc = call(GetItemInfo, link)
  if not ilvl then return nil end
  local slots = SLOTS[loc or ""]
  if not slots or (tonumber(req) or 0) > level() then return false end
  local classID, sub = select(6, call(GetItemInfoInstant, link))
  if classID == 4 and loc ~= "INVTYPE_CLOAK" and (sub or 0) >= 1 and (sub or 0) <= 4 then
    local _, cls = call(UnitClass, "player")
    if (sub or 0) > (ARMOR[cls or ""] or 1) then return false end
  end
  local worst
  for _, slot in ipairs(slots) do
    local have = call(GetInventoryItemLink, "player", slot)
    local hl = have and select(4, call(GetItemInfo, have)) or 0
    if not have then hl = 0 end
    worst = (worst and worst < hl) and worst or hl
  end
  return ilvl > (worst or 0)
end
-- -> { money (copper) or nil, xp, upgrade = the item's name, rep = a useful faction's ID }, done = false when an
-- item's details weren't there yet (asked again at the next look). Reading a quest's rewards means selecting its row in
-- the log (the old API): the selection you had is put back.
local rewardMemo = {}
function ClearLog.Rewards(q, row)
  local m = rewardMemo[q]
  if m then return m end
  local out = { done = true }
  if not (row and row.row and SelectQuestLogEntry) then return out end
  -- (not while the quest log is open: its selection would jump under you - asked at the next look)
  if QuestLogFrame and QuestLogFrame.IsShown and QuestLogFrame:IsShown() then out.done = false; return out end
  local was = call(GetQuestLogSelection)
  call(SelectQuestLogEntry, row.row)
  out.money = call(GetQuestLogRewardMoney)
  out.xp = call(GetQuestLogRewardXP)
  for _, kind in ipairs({ "reward", "choice" }) do
    local n = call(kind == "reward" and GetNumQuestLogRewards or GetNumQuestLogChoices) or 0
    for k = 1, n do
      local link = call(GetQuestLogItemLink, kind, k)
      local up = ClearLog.Upgrade(link)
      if up == nil then out.done = false elseif up and not out.upgrade then out.upgrade = (call(GetItemInfo, link)) or "an item" end
    end
  end
  local nf = call(GetNumQuestLogRewardFactions) or 0
  for k = 1, nf do
    local id = call(GetQuestLogRewardFactionInfo, k)
    if ClearLog.USEFUL_REP[id] then out.rep = id; break end
  end
  if was then call(SelectQuestLogEntry, was) end
  if out.done then rewardMemo[q] = out end
  return out
end

----------------------------------------------------------------------------------------------------------------
-- Places: where each open objective is and where it is handed in
----------------------------------------------------------------------------------------------------------------
-- the plan's own steps of quest q, any route of the plan: { obj = { [index or match] = step }, objs = { steps },
-- turnin = step }
local function planSteps(q)
  local out = { objs = {} }
  local function scan(r)
    for _, s in ipairs(ns.Steps(r)) do
      if s.q == q and s.m and s.x and not s.clearLog then
        if s.k == "obj" and not s.unknown then out.objs[#out.objs + 1] = s
        elseif s.k == "turnin" and not out.turnin then out.turnin = s end
      end
    end
  end
  -- (the route you're on first, then the others that have the quest: a packed one is unpacked only when needed)
  if BeelineData then scan(BeelineData) end
  if #out.objs == 0 or not out.turnin then
    for _, r in ipairs(ns.Routes()) do
      if r ~= BeelineData and ns.QuestIds(r)[q] then
        scan(r)
        if #out.objs > 0 and out.turnin then break end
      end
    end
  end
  return out
end
-- the dungeon whose quest q is (its work inside): its instance map ID
local dungeonOfQ, dungeonSrc
function ClearLog.Dungeon(q)
  if not dungeonOfQ or dungeonSrc ~= ns.DUNGEON_QUESTS then
    dungeonOfQ, dungeonSrc = {}, ns.DUNGEON_QUESTS
    for id, d in pairs(ns.DUNGEON_QUESTS or {}) do
      for qs in tostring(d.ids or ""):gmatch("%d+") do dungeonOfQ[tonumber(qs)] = id end
    end
  end
  return dungeonOfQ[q]
end
function ClearLog.DungeonName(id)
  local n = call(GetRealZoneText, id)
  if type(n) == "string" and n ~= "" then return n end
  return (ns.DUNGEONS and ns.DUNGEONS[id]) or "a dungeon"
end
-- the game's next waypoint for a quest: m, x, y (where it sends you for it), or nil
local function waypoint(q)
  local m, x, y = call(C_QuestLog and C_QuestLog.GetNextWaypoint, q)
  if type(m) == "number" and type(x) == "number" and type(y) == "number" and x > 0 and y > 0 then return m, x, y end
end
-- quest q's stops still to do: { obj steps..., turnin step }, each a fresh step table (s.clearLog). Objectives from the
-- game (its lines, by index; done ones left out); their places from the plan's steps of the quest, then the elite / side /
-- item tables; none known: an unknown step at the hand-in (the game's marker places it: Spots.lua)
function ClearLog.Stops(q, title)
  local S = ns.State
  local Q = S.Quest(q)
  if not (Q and Q.on) then return {} end
  local ready = Q.complete or Q.noObjectives
  local P = planSteps(q)
  local el = ns.ELITE_QUESTS and ns.ELITE_QUESTS[q]
  local side = (ns.SIDE_QUESTS and ns.SIDE_QUESTS[q]) or (ns.ITEM_QUESTS and ns.ITEM_QUESTS[q])
  local out = {}
  -- the hand-in
  local t
  local e = BeelineEnders and BeelineEnders[q]
  if e and e.m then t = { npc = e.npc, m = e.m, x = e.x, y = e.y }
  elseif P.turnin then local s = P.turnin; t = { npc = s.npc, m = s.m, x = s.x, y = s.y, wp = s.wp, z = s.z }
  elseif side and side.e then t = { npc = side.e[1], m = side.e[2], x = side.e[3], y = side.e[4] }
  elseif el then t = { npc = el[15], m = el[11], x = el[12], y = el[13] }
  elseif ready then local m, x, y = waypoint(q); if m then t = { m = m, x = x, y = y } end end
  if not ready then
    for o, ob in ipairs(Q.objectives or {}) do
      if not ob.finished then
        -- (its words without the count: "4/10 Prideclaw Pelt" kept as the step's text would stay 4/10 on the card's top
        -- line while the bar below counts on)
        local words = ns.Util.Countless(ob.text or "")
        local s = { k = "obj", o = o, text = words ~= "" and words or title, r = 60 }
        -- (the plan's step for this line: by its index, else the only one)
        local p
        for _, ps in ipairs(P.objs) do if ps.o == o then p = ps; break end end
        if not p and #P.objs == 1 and #(Q.objectives or {}) == 1 then p = P.objs[1] end
        if p then
          s.m, s.x, s.y, s.r, s.wp, s.z = p.m, p.x, p.y, p.r or 60, p.wp, p.z
          s.match, s.target, s.loot, s.item, s.use = p.match, p.target, p.loot, p.item, p.use
        else
          local spot
          for _, eo in ipairs(el and el[16] or {}) do if eo[1] == o and eo[4] then spot = eo[4]; s.match = eo[3]; s.target = eo[2] == "Kill" and eo[3] or nil; break end end
          local so = side and side.o and side.o[o]
          if not spot and so and so[3] then spot = so[3]; s.match = so[2] end
          if spot then s.m, s.x, s.y = spot[1], spot[2], spot[3]
          else
            local m, x, y = waypoint(q)
            if m then s.m, s.x, s.y = m, x, y
            elseif t then s.m, s.x, s.y = t.m, t.x, t.y end
            s.unknown = true
          end
        end
        if s.m then out[#out + 1] = s end
      end
    end
    -- (no objective lines at all, not ready: one stop for the work, where the game sends you)
    if #out == 0 and #(Q.objectives or {}) == 0 then
      local m, x, y = waypoint(q)
      if m then out[#out + 1] = { k = "obj", text = title, m = m, x = x, y = y, r = 60, unknown = true } end
    end
  end
  if t then out[#out + 1] = { k = "turnin", npc = t.npc, m = t.m, x = t.x, y = t.y, wp = t.wp, z = t.z, r = 6 } end
  for _, s in ipairs(out) do
    s.q, s.name, s.clearLog, s.zone = q, title, true, ns.Util.MapName(s.m)
  end
  return out
end

----------------------------------------------------------------------------------------------------------------
-- The verdict
----------------------------------------------------------------------------------------------------------------
local function wd(m, x, y)
  if not (HBD and m and x) then return nil end
  local a, b, c = HBD:GetWorldCoordinatesFromZone(x, y, m)
  return a and { a, b, c } or nil
end
local function apart(p, w)
  if not (p and w) then return ClearLog.CROSS_YD end
  if p[3] ~= w[3] then return ClearLog.CROSS_YD end
  return math.sqrt((p[1] - w[1]) ^ 2 + (p[2] - w[2]) ^ 2)
end
-- the follow-ups still to come after q (the plan's unlocks, the longest chain on; at most 10 looked through)
local function chainLeft(q, depth, seen)
  depth, seen = depth or 0, seen or {}
  if depth >= 10 or seen[q] then return 0 end
  seen[q] = true
  local best = 0
  for _, n in ipairs((BeelineUnlocks and BeelineUnlocks[q]) or {}) do
    if not ns.State.IsCompleted(n) then
      local d = 1 + chainLeft(n, depth + 1, seen)
      if d > best then best = d end
    end
  end
  return best
end
ClearLog.ChainLeft = chainLeft
-- the attunement or key trip of the plan quest q leads toward: the trip's tag ("Onyxia's Lair attunement"), or nil
local function attunement(q)
  for _, r in ipairs(ns.Routes()) do
    if r.special and (r.group == "attune" or r.group == "key") and ns.QuestIds(r)[q] then return r.tag or r.dungeonName or r.title end
  end
end
ClearLog.Attunement = attunement

-- Reward against effort, for each quest: info.drop (advice: not worth it) with info.why, the plain reason
-- ("elite - needs a group", "inside Blackrock Depths", "the only quest in Silithus", "start of a long chain"), and
-- info.good (what it pays: "an upgrade", "Argent Dawn rep", "toward Onyxia's Lair attunement", "gold") for the rest.
--   needs a group (elite, dungeon or raid): drop - whatever it pays (you'd need a group: Keep it if you have one);
--   cheap - its zone has other quests you'd do, or it's the zone you're in: worth it, whatever it pays;
--   the only quest in a far zone: worth it only for a reward (an upgrade, useful rep, an attunement, GOLD_GOOD gold);
--   the start of a long chain (CHAIN_LONG follow-ups) with no reward: drop;
--   else worth it.
function ClearLog.Judge(list, me)
  -- the reward words, and the group effort
  for _, it in ipairs(list) do
    local rw = it.rewards or {}
    local good = {}
    if rw.upgrade then good[#good + 1] = "an upgrade" end
    if rw.rep then
      local name = call(GetFactionInfoByID, rw.rep)
      good[#good + 1] = (type(name) == "string" and name or "useful") .. " rep"
    end
    if it.attune then good[#good + 1] = "toward " .. it.attune end
    local money = rw.money
    if money == nil and it.xp then money = it.xp * ClearLog.XP_COPPER end
    if (money or 0) >= ClearLog.GOLD_GOOD then good[#good + 1] = "gold" end
    it.good, it.rewardN = good, #good
    it.drop, it.why = nil, nil
    -- (a finished quest is never advice to drop: the work is done, only its hand-in is left, and that is what pays)
    if it.ready then -- keep
    elseif it.dungeon then it.drop, it.why = true, "inside " .. ClearLog.DungeonName(it.dungeon)
    elseif it.tag == "raid" then it.drop, it.why = true, "a raid quest"
    elseif it.tag == "dungeon" then it.drop, it.why = true, "a dungeon quest"
    elseif it.group then it.drop, it.why = true, "elite - needs a group" end
  end
  -- the zones of the rest: how many quests each has, and where it is
  local zones = {}
  for _, it in ipairs(list) do
    if not it.drop and it.m then
      local z = zones[it.m]; if not z then z = { n = 0, w = it.w }; zones[it.m] = z end
      z.n = z.n + 1
    end
  end
  local here = ns.State.Position and ns.State.Position()
  for _, it in ipairs(list) do
    if not it.drop and not it.ready then
      local z = it.m and zones[it.m]
      local cheap = z and (z.n > 1 or it.m == here)
      if not cheap and it.m then
        -- (where you are unknown: not far)
        local far = me ~= nil and apart(me, it.w) >= ClearLog.FAR_YD
        for m2, z2 in pairs(zones) do if m2 ~= it.m and apart(z2.w, it.w) < ClearLog.FAR_YD then far = false; break end end
        if far and it.rewardN == 0 then it.drop, it.why = true, "the only quest in " .. (it.zone or "its zone") end
      end
      if not it.drop and not cheap and it.rewardN == 0 and (it.chain or 0) >= ClearLog.CHAIN_LONG then
        it.drop, it.why = true, (ns.QUEST_PRE and ns.QUEST_PRE[it.q]) and "a long chain to go" or "start of a long chain"
      end
    end
  end
end

----------------------------------------------------------------------------------------------------------------
-- The look: once per log change or decision
----------------------------------------------------------------------------------------------------------------
local memo, memoSig
-- what the look depends on: your log (its quests, ready or not), your decisions, your level
function ClearLog.Sig()
  local set = ns.State.LogSet and ns.State.LogSet()
  local ids = {}
  if set then for q in pairs(set) do ids[#ids + 1] = q end
  else for _, q in ns.State.LogQuests() do ids[#ids + 1] = q end end
  table.sort(ids)
  local parts = {}
  for k, q in ipairs(ids) do
    parts[k] = q .. (ns.State.QuestReady(q) and "r" or "") .. (ClearLog.Kept(q) and "k" or "") .. (ClearLog.Dropped(q) and "d" or "")
  end
  -- (and the route and level: a look is about the plan you're on)
  return table.concat(parts, ",") .. "@" .. tostring(BeelineData) .. ":" .. level(), ids
end
-- -> { quests = { info... } (your log), route = { info... } (worth doing or kept, in the order to do them),
--      drop = { info... } (advice not yet answered), zones = { { name, n } } (the route's, in order), places (zones of
--      the whole log), count (quests in your log) }
-- info: { q, name, m (its zone's map), zone, w, stops, drop, why, good, kept }
function ClearLog.Build()
  local sig, ids = ClearLog.Sig()
  if memo and memoSig == sig then return memo end
  local rows = ClearLog.ReadLog()
  local me
  if HBD then local x, y, inst = HBD:GetPlayerWorldPosition(); if x then me = { x, y, inst } end end
  local list = {}
  for _, q in ipairs(ids) do
    local row = rows[q]
    local title = ClearLog.Title(q, row)
    local it = { q = q, name = title, header = row and row.header, group = (row and row.group) or (ns.Elite and ns.Elite.Is(q)) or nil,
      tag = row and row.tag, dungeon = ClearLog.Dungeon(q), attune = attunement(q), chain = chainLeft(q), kept = ClearLog.Kept(q),
      ready = ns.State.QuestReady(q) and true or nil }
    local sq = (ns.SIDE_QUESTS and ns.SIDE_QUESTS[q]) or (ns.ITEM_QUESTS and ns.ITEM_QUESTS[q])
    it.xp = sq and sq.xp or nil
    it.rewards = ClearLog.Rewards(q, row)
    it.stops = ClearLog.Stops(q, title)
    local first = it.stops[1]
    if first then it.m, it.zone, it.w = first.m, first.zone, wd(first.m, first.x, first.y) end
    it.zone = it.zone or it.header
    list[#list + 1] = it
  end
  ClearLog.Judge(list, me)
  local route, drop, places, seen = {}, {}, 0, {}
  for _, it in ipairs(list) do
    local z = it.zone or "?"
    if not seen[z] then seen[z] = true; places = places + 1 end
    if (not it.drop or it.kept) and not ClearLog.Dropped(it.q) then route[#route + 1] = it
    elseif it.drop and not it.kept and not ClearLog.Dropped(it.q) then drop[#drop + 1] = it end
  end
  local order = ClearLog.Order(route, me)
  local zones, zi = {}, {}
  for _, it in ipairs(order) do
    local z = it.zone or "?"
    if not zi[z] then zi[z] = { name = z, n = 0 }; zones[#zones + 1] = zi[z] end
    zi[z].n = zi[z].n + 1
  end
  memo, memoSig = { quests = list, route = order, drop = drop, zones = zones, places = places, count = #list, sig = sig }, sig
  return memo
end
function ClearLog.Forget() memo, memoSig = nil, nil end
-- the route's order: a zone at a time, the nearest zone next (from you, then from the zone you finished), and inside a
-- zone the nearest quest next. Straight lines (another continent: CROSS_YD) - the live solve times the real way there.
function ClearLog.Order(route, me)
  local left, out = {}, {}
  for _, it in ipairs(route) do left[#left + 1] = it end
  local at = me
  while #left > 0 do
    -- the nearest quest (its first stop) from where you are; then every quest of its zone, nearest first
    local bi, bd
    for k, it in ipairs(left) do local d = apart(at, it.w); if not bd or d < bd or (d == bd and it.q < left[bi].q) then bi, bd = k, d end end
    local zm = left[bi].m
    repeat
      local it = table.remove(left, bi)
      out[#out + 1] = it
      at = it.w or at
      bi, bd = nil, nil
      for k, x in ipairs(left) do
        if x.m == zm then local d = apart(at, x.w); if not bd or d < bd or (d == bd and x.q < left[bi].q) then bi, bd = k, d end end
      end
    until not bi
  end
  return out
end
-- "14 quests in 4 zones" (the What now? card), "Your log is empty"
function ClearLog.Preview()
  local b = ClearLog.Build()
  if b.count == 0 then return "Your log is empty" end
  return b.count .. (b.count == 1 and " quest" or " quests") .. " in " .. b.places .. (b.places == 1 and " zone" or " zones")
end
-- while clearing, the footer: "9 quests in 3 zones left"
function ClearLog.LeftText()
  local b = ClearLog.Build()
  local n = #b.route
  if n == 0 then return "" end
  return n .. (n == 1 and " quest" or " quests") .. " in " .. #b.zones .. (#b.zones == 1 and " zone" or " zones") .. " left"
end

----------------------------------------------------------------------------------------------------------------
-- The route: its stops on the plan's steps
----------------------------------------------------------------------------------------------------------------
local applied = { list = nil, sig = nil }
local function strip(list)
  if not list then return false end
  local n = 0
  for j = #list, 1, -1 do if list[j].clearLog then table.remove(list, j); n = n + 1 end end
  if n > 0 then ns.Engine.StepsChanged(list) end
  return n > 0
end
-- -> true when the steps changed
function ClearLog.Apply()
  local E = ns.Engine
  local d = BeelineData
  local list = d and d.steps
  local on = E.Finishing()
  if applied.list and applied.list ~= list then strip(applied.list); applied.list, applied.sig = nil, nil end
  if not (on and list) then
    local changed = strip(list)
    applied.list, applied.sig = nil, nil
    return changed
  end
  local b = ClearLog.Build()
  if applied.list == list and applied.sig == b.sig then return false end
  strip(list)
  for _, it in ipairs(b.route) do
    for _, s in ipairs(it.stops) do
      -- (fresh copies: a step is remembered by its table, and the look's are kept for the screens)
      local c = {}; for k, v in pairs(s) do c[k] = v end
      list[#list + 1] = c
    end
  end
  E.StepsChanged(list)
  applied.list, applied.sig = list, b.sig
  if ns.Why then ns.Why("path", string.format("clear my log: %d quests routed, %d to drop", #b.route, #b.drop)) end
  return true
end
-- (after a login or a route change: Engine.PASSES)
ns.Engine.ClearLogStops = function() return ClearLog.Apply() end
table.insert(ns.Engine.PASSES, { "clearlog", "ClearLogStops" })
local function refreshSoon()
  local ok, changed = pcall(ClearLog.Apply)
  if not ok then if ns.LogError then ns.LogError("clearlog", changed) end return end
  if changed then ns.Engine.StateChanged(); ns.Engine.Refresh() end
end
local function onLog() ClearLog.Forget(); local E = ns.Engine; ((E.Idle and E.Idle(refreshSoon)) or refreshSoon)() end
-- a quest taken, finished, handed in or dropped (the full look, FR_STATE): the look again, cheap when nothing changed
-- (Build's signature); a route change or a level: the steps on the new list
ns.On("FR_STATE", function() if ns.Engine.Finishing() or (applied.list ~= nil) then onLog() end end)
ns.On("FR_ROUTE_CHANGED", function() if applied.list or ns.Engine.Finishing() then onLog() end end)
ns.On("PLAYER_LEVEL_UP", function() C_Timer.After(0.5, onLog) end)

----------------------------------------------------------------------------------------------------------------
-- The choices: start / stop, Keep / Drop, Undo
----------------------------------------------------------------------------------------------------------------
-- the screen the card shows over the route: the log's overview with the drop advice (true right after you start, and
-- from the footer's Log button)
ClearLog.reviewing = false
function ClearLog.Start()
  -- (the not-worth-it list first, when there is one; none: straight to the quests)
  ClearLog.Forget()
  ClearLog.reviewing = #ClearLog.Build().drop > 0
  ns.Engine.SetFinishing(true)
end
function ClearLog.Review(on) ClearLog.reviewing = on and true or false; ns.Fire("FR_STEP", ns.Engine.Shown()) end
-- the last Keep or Drop, for Undo: { q, kind = "keep" | "drop" }
ClearLog.last = nil
local function decided()
  ClearLog.Forget()
  refreshSoon()
  ns.Fire("FR_STEP", ns.Engine.Shown())
end
function ClearLog.Keep(q)
  if not q then return end
  store("clearKeep")[q] = true
  if ns.char.clearDrop then ns.char.clearDrop[q] = nil end
  ClearLog.last = { q = q, kind = "keep" }
  if ns.Why then ns.Why("path", "clear my log: kept " .. q) end
  decided()
end
-- off the advice and the route; asks (the game's abandon behind a Yes) whether to remove it from your log too
function ClearLog.Drop(q, name)
  if not q then return end
  store("clearDrop")[q] = true
  if ns.char.clearKeep then ns.char.clearKeep[q] = nil end
  ClearLog.last = { q = q, kind = "drop" }
  if ns.Why then ns.Why("path", "clear my log: dropped " .. q) end
  decided()
  if ns.State.OnQuest(q) and StaticPopup_Show then StaticPopup_Show("BEELINE_CLEAR_DROP", name or ("quest " .. q), nil, { id = q, title = name }) end
end
function ClearLog.Undo()
  local l = ClearLog.last
  if not l then return end
  ClearLog.last = nil
  if ns.char.clearKeep then ns.char.clearKeep[l.q] = nil end
  if ns.char.clearDrop then ns.char.clearDrop[l.q] = nil end
  decided()
end
if StaticPopupDialogs then
  StaticPopupDialogs["BEELINE_CLEAR_DROP"] = {
    text = "Also remove %s from your quest log?", button1 = YES or "Yes", button2 = NO or "No", timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function(self, data) if data and ns.LogCheck and ns.LogCheck.Abandon then ns.LogCheck.Abandon(data.id, data.title, "a quest you dropped at level 60") end end,
  }
end
-- "Dungeons & attunements": the side trips window, on its attunements when there are any for you
function ClearLog.Trips()
  local D = ns.Dungeons
  if not D then return end
  local av = D.Available and D.Available() or {}
  D.Show(av.attune and "attune" or "dungeons")
end
-- "I'm done": the card tucked away (collapsed; its expand button brings it back)
function ClearLog.Done()
  ns.db.collapsed = true
  if ns.Rail and ns.Rail.Manual then ns.Rail.Manual() end
  if ns.Card and ns.Card.Update then ns.Card.Update() end
end

-- 3.9 and before: "Finish my quests" (ns.char.finish60) - the same mode
function ClearLog.Migrate()
  local c = ns.char
  if c and c.finish60 then c.clearLog = true; c.finish60 = nil end
end
ns.On("FR_LOADED", function() pcall(ClearLog.Migrate) end)
