-- The step card's words (no frames): what a step says, a trip's headline and lines, the step's note, the footer line.
-- The card itself: UI/Card.lua; its secure buttons: UI/Card/Secure.lua; its footer: UI/Card/Footer.lua.
-- Dead simple: the headline is the current action, at most one sub-line, the reasons behind the "?" button.
local _, ns = ...
local pcall = ns.PCall or pcall -- (a job never pauses under it: Core.lua)
local Style = ns.Style
local C = Style.C
local Card = {}
ns.Card = Card

-- the card's layout sizes, shared by its files
Card.PAD, Card.DIST_W = 14, 64

local function steps() return BeelineData and BeelineData.steps or {} end

-- quests numbered from 10000 up came after the original game (all of its quests are below that): Forever's own and
-- other later additions, whose quest data is younger and can miss what unlocks them
Card.NEW_QUEST_MIN = 10000
function Card.IsNewQuest(q) return type(q) == "number" and q >= Card.NEW_QUEST_MIN end
function Card.Describe(s)
  local kind = Style.Kind(s)
  local verb = Style.Hex(kind.color) .. (kind.verb or "") .. "|r"
  local qc = Style.Hex(Style.QuestColor(s.level))
  local title, detail
  -- (a quest's title in the client's language when the game knows it: ns.Util.QuestTitle; the plan's English otherwise)
  local qname = ns.Util.QuestTitle(s.q, s.name)
  if s.k == "accept" or s.k == "turnin" then
    title = verb .. " " .. qc .. (qname or ("quest " .. tostring(s.q))) .. "|r"
    detail = s.npc and ((s.k == "accept" and "from " or "to ") .. s.npc) or nil
    -- (a pick-up an item starts, on a trip: its use button is above the card)
    if s.k == "accept" and s.item and not s.npc then
      local bank = ns.QuestItems and ns.QuestItems.BankNote and ns.QuestItems.BankNote(s.item)
      detail = bank and ("the " .. (s.itemName or "item") .. " that starts it: " .. bank)
        or ("use the " .. (s.itemName or "item") .. " (the icon above the card)")
    end
    -- one who walks a route (Patrol.lua): not at the pin, somewhere along the route the map draws
    if detail and ns.Patrol and ns.Patrol.For(s) then detail = detail .. " - walks a route, see the map" end
  elseif s.k == "obj" then
    -- who the item comes from (the plan's from: "Shadowforge mobs", a vendor, the pack it comes in) goes beside the quest:
    -- "A Dwarf and His Tools - from Shadowforge mobs". The title then drops the mobs the planner listed in its words
    -- ("Collect 8 Tough Wolf Meat (Ragged Timber Wolf, Ragged Young Wolf)"), not where it is done ("(in Uldaman)")
    -- (no count on the top line - the bar below has the live one: a stop added from the log before 3.20.11 kept the
    -- game's line as it was then, "4/10 Prideclaw Pelt")
    local text = (s.text and ns.Util.Countless(s.text)) or "Objective"
    if text == "" then text = s.text end
    if s.from then text = text:gsub(" %((.-)%)$", function(inner) if not inner:find("^in ") then return "" end end) end
    -- (a client in another language: the step's own quest log line, in its words - "Zähes Wolfsfleisch" - when the log has it)
    if not ns.ENGLISH then local o = ns.Engine.ObjectiveFor(s); if o and o.text ~= "" then text = ns.Util.Countless(o.text) end end
    -- (an object that is the thing itself says it once: "Loot Augustus' Receipt Book", not "Loot 1 Augustus' Receipt Book
    -- from Augustus' Receipt Book" - three lines under a trip's headline)
    local n, item, src = text:match("^Loot (%d+) (.-) from (.+)$")
    if item and item == src then text = "Loot " .. (n == "1" and "" or (n .. " ")) .. item end
    title = Style.Hex(kind.color) .. text .. "|r"
    detail = qname and (qc .. qname .. "|r") or nil
    if s.from then detail = (detail and (detail .. " - ") or "") .. "from " .. s.from end
  elseif s.k == "fly" and s.boat then
    -- the planner names the town the boat docks at ("Boat to Auberdine"); dest is only the zone
    title = Style.Hex(kind.color) .. (s.text or ((kind.verb or "") .. " " .. (s.dest or ""))) .. "|r"
    detail = s.npc
  elseif s.k == "fly" or s.k == "hearth" then
    -- (to a zone with no flight master of your side: "Travel to", not "Fly to" - "Fly to" reads as a flight path that
    -- isn't there)
    if s.k == "fly" and s.to and ns.FLIGHT and not ns.FLIGHT[s.to] then verb = Style.Hex(kind.color) .. "Travel to|r" end
    title = verb .. " " .. (s.dest or s.text or "")
    detail = s.npc
  elseif s.k == "fp" then
    title = verb .. (s.fp and (" - " .. s.fp) or "")
    detail = s.npc and ("talk to " .. s.npc) or nil
  elseif s.k == "ah" then
    title = verb .. " " .. (s.text or "buy quest items")
    detail = s.npc and ("talk to " .. s.npc) or nil
  elseif s.k == "bind" then
    title = verb .. (s.bind and (" in " .. s.bind) or "")
    detail = s.npc and ("talk to " .. s.npc) or nil
  elseif s.k == "train" then
    title = verb .. " " .. (s.text or "your new spells")
    detail = s.npc
  elseif s.k == "bonus" then
    title = verb .. " " .. Style.Hex(kind.color) .. (s.text or "") .. "|r"
    detail = nil
  elseif s.k == "grind" then
    title = verb .. string.format(" to level %d%s", s.level or 0, (s.xp and s.xp > 0) and string.format(" + %d xp", s.xp) or "")
    detail = s.text
  else
    title = s.text or ""
  end
  return title, detail
end
-- the next home bases in one order (the card's rows and the base nudge): the plan's pick first, then the zone's XP an
-- hour (ns.ZoneRate, as Where to? ranks them), then the XP left there
function Card.BaseOrder(a, b)
  if (a.best and 1 or 0) ~= (b.best and 1 or 0) then return a.best and true or false end
  local ra, rb = ns.ZoneRate and ns.ZoneRate(a), ns.ZoneRate and ns.ZoneRate(b)
  if ra and rb and ra ~= rb then return ra > rb end
  return (a.xpLeft or 0) > (b.xpLeft or 0)
end
local function plain(t) return ((t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
Card.Plain = plain

-- the step's note, with what the game says about its gear reward (Quests.lua RewardNote)
function Card.Note(s) return s and (ns.Quests and ns.Quests.RewardNote and ns.Quests.RewardNote(s) or s.note) end

-- The plan's note in its parts. The planner joins them with " - " (tools/route2.js: "Fun reward: ", "Reward: ",
-- "Heads up: " and its reasons; tools/ensure-steps.js: "Escort: "): our own plan data's words, never the game's.
-- -> { own (the hand-written rest), reward, escort (the escort's advice), escortRisk, elites (the most of a reason
-- "N elites around the objective"), heads (the other reasons, once each) }, or nil. Memoized per step and note, so a
-- card refresh pays for it once.
local PARTS = { "Fun reward: ", "Reward: ", "Heads up: ", "Escort: " }
local partsMemo = setmetatable({}, { __mode = "k" })
function Card.NoteParts(s)
  local note = Card.Note(s)
  if not note or note == "" then return nil end
  local m = partsMemo[s]
  if m and m.note == note then return m.p end
  local t = note
  for _, pre in ipairs(PARTS) do t = t:gsub(" %- (" .. pre .. ")", "\1%1") end
  local p, own, rewards, seen = { heads = {} }, {}, {}, {}
  for piece in (t .. "\1"):gmatch("([^\1]*)\1") do
    if piece:find("^Heads up: ") then
      for r in (piece:sub(11) .. ", "):gmatch("(.-), ") do
        local n = tonumber(r:match("^(%d+) elites"))
        if n then p.elites = math.max(p.elites or 0, n)
        elseif r:find("^escort") then p.escortRisk = true
        elseif r:match("%S") and not seen[r] then seen[r] = true; p.heads[#p.heads + 1] = r end
      end
    elseif piece:find("^Escort: ") then p.escort = piece
    elseif piece:find("^Fun reward: ") or piece:find("^Reward: ") then rewards[#rewards + 1] = piece
    elseif piece:match("%S") then own[#own + 1] = piece end
  end
  p.own = #own > 0 and table.concat(own, " - ") or nil
  p.reward = #rewards > 0 and table.concat(rewards, " - ") or nil
  partsMemo[s] = { note = note, p = p }
  return p
end
-- the card's safety line from a note's parts: an escort, elites (what fails the quest or gets you killed), short. The
-- escort's full advice is in the "?". -> line or nil
function Card.SafetyLine(p)
  if not p then return nil end
  local escort = p.escort or p.escortRisk
  if escort and p.elites then return "Heads up: escort, " .. p.elites .. " elites around the objective" end
  if p.escort then return p.escort:match("^(.-%.)%s") or p.escort end
  if p.escortRisk then return "Heads up: escort (can fail)" end
  if p.elites then return "Heads up: " .. p.elites .. " elites around the objective" end
end

-- The trip the card leads with, when reaching step s means more than a walk: a travel step's live trip, any trip of
-- several legs, one that starts with a flight, a boat, a portal or the hearthstone, and "sit tight" on a flight or a boat.
-- The card's title is then the leg you're on ("Fly to Westfall", not a numbered list of every leg), its detail where
-- it ends ("then on to Stranglethorn Vale"), and the other legs are in the "?" (UI/Explain.lua). A ride straight to
-- the step keeps the step's own title.
-- -> trip, legs; nil
local LEG_KIND = { fly = "fly", via = "fly", onflight = "fly", ride = "ride", boat = "boat", aboard = "boat", hearth = "hearth" }
local TRIP_LONG = { unreachable = true, fly = true, boat = true, hearth = true, spell = true, via = true }
function Card.TripHead(s)
  if not (s and s.k ~= "hearth" and ns.Engine.TravelFor) then return nil end
  if ns.Engine.view and s.k ~= "fly" then return nil end
  local trip = ns.Engine.TravelFor(s)
  local legs = trip and (trip.legs or { trip })
  if not (legs and legs[1]) then return nil end
  -- (the trip there you skipped: the step heads the card, the trip is a line under it)
  if s.k ~= "fly" and ns.Engine.SkippedTripInto and ns.Engine.SkippedTripInto(s) then return nil end
  if s.k == "fly" or #legs > 1 or trip.how == "aboard" or TRIP_LONG[legs[1].how] then return trip, legs end
  return nil
end
-- a leg's kind (its colour), and its words with the verb in that colour (all of them, whole, when there is no verb
-- after which more follows) -> text, plain words
local function legKind(l) return Style.KIND[LEG_KIND[l.how] or "travel"] or Style.KIND.travel end
local function legText(l, kind, whole)
  local say = (ns.Travel and ns.Travel.LegSay(l)) or l.text or ""
  local verb, rest = say:match("^(%S+)%s+(.+)$")
  if verb then return Style.Hex(kind.color) .. verb .. "|r " .. rest, say end
  return whole and (Style.Hex(kind.color) .. say .. "|r") or say, say
end
Card.LegKind, Card.LegText = legKind, legText
-- the headline: the leg you're on, its verb in the leg's colour -> kind, title, plain headline
function Card.TripTitle(legs)
  local kind = legKind(legs[1])
  local title, head = legText(legs[1], kind, true)
  return kind, title, head
end
-- the line under it: where the trip ends. A travel step: "then on to Stranglethorn Vale" (nothing when the headline
-- already goes there); a quest step: "then Accept Hearts of the Lost in Wetlands"; a quest's work by its quest:
-- "then Pearl Diving in Stranglethorn", not "then Loot 9 Blue Pearl from Giant Clam in Stranglethorn" (with the flight
-- master's line above it, three lines under the headline)
-- (short: under the flight master's line, a goal of more than GOAL_SHORT letters without its zone - one line each)
Card.GOAL_SHORT = 32
function Card.TripGoal(s, legs, head, short)
  if s.k == "fly" then
    local place = s.boat and ((s.text or ""):match("^Boat to (.+)$") or s.dest) or s.dest or s.text
    if not place or (#legs == 1 and (head or ""):find(place, 1, true)) then return nil end
    return "then on to " .. place
  end
  local what = plain((Card.Describe(s)))
  if s.k == "obj" and s.q then local qn = ns.Util.QuestTitle(s.q, s.name); if qn and qn ~= "" then what = qn end end
  local pm = ns.State.Position()
  local zname = s.zone and ns.Util.ZoneShown(s.m, s.zone)
  local zone = (not short and zname and s.m and pm ~= s.m and not what:find(zname, 1, true)) and (" in " .. Style.ShortZone(zname)) or ""
  return "then " .. what .. zone
end
-- The step's note: ONE line under the headline (dead simple: the headline is the action, one sub-line, the rest behind
-- the "?"). Which line, first that has one:
--   1. the step's state: in your bank, not in your log, not finished, waits (a level, an earlier quest), log full, rare
--      drops; a flight's own how ("Ride there - ..."); a bonus objective's place;
--   2. safety: an escort or elites (Card.SafetyLine), a hand-written warning, a trip leg through hostile ground;
--   3. a flight path to pick up first, on the trip;
--   4. else one plain line: why the card left the plan (Explain.Ground: a big saving, a skipped quest's XP, a step that
--      waits - never a reorder's "shorter order", which the "?" has), the trip's leg when it isn't the headline, the
--      step's own hand-written instruction.
-- Everything else the step has to say - the reward, the escort's advice, the other heads-ups, the hand-in run, mobs
-- also elsewhere, a leg's extra - goes behind the "?" (Explain.Lines reads Card.More()).
-- -> text, color, more ({ { text, color }, ... } or nil)
local WARN_MORE, DIM_MORE, GOLD_MORE = C.warn, C.sub, C.gold
local GOLD = "|cffffd25a"
function Card.StepNote(s, i, status, headTrip)
  local more
  local function add(t, c) if t and t ~= "" then more = more or {}; more[#more + 1] = { plain(t), c or DIM_MORE } end end
  local p = Card.NoteParts(s)
  local safe = Card.SafetyLine(p)
  -- (a hand-written warning: the plan's note flagged as one, with no escort or heads-up of the planner's in it)
  local ownWarn = p and p.own and s.warn and not (safe or p.heads[1]) and p.own or nil
  local own = p and p.own
  -- the note's parts the face doesn't show, behind the "?" (shownSafe, shownOwn: what the face line is)
  local function rest(shownSafe, shownOwn)
    if not p then return end
    if safe and not shownSafe then add(safe, WARN_MORE) end
    if p.escort and not (shownSafe and safe == p.escort) then add(p.escort, WARN_MORE) end
    if p.heads[1] then add("Heads up: " .. table.concat(p.heads, ", "), WARN_MORE) end
    if p.reward then add(p.reward) end
    if own and not shownOwn then add(own, s.warn and WARN_MORE or nil) end
  end
  -- what the "?" gets whatever the face shows: a hand-in run here, the same mobs elsewhere
  local run = ns.Next and ns.Next.Batch and ns.Next.Batch(i)
  local function extras()
    if run then add(string.format("Hand-in run here: %d quests, about %s XP", run.n, BreakUpLargeNumbers and BreakUpLargeNumbers(run.xp) or tostring(run.xp)), GOLD_MORE) end
    add(Card.AlsoNote(s))
  end
  local function done(text, color, shownSafe, shownOwn) rest(shownSafe, shownOwn); extras(); return text, color, more end

  -- 1. the step's state
  -- the thing to collect is in your bank: the quest only counts what's in your bags (the bank, a rested-XP stash) -
  -- take it out rather than farm it again
  if s.k == "obj" and s.item and ns.GetItemCount then
    local okA, all = pcall(ns.GetItemCount, s.item, true)
    local okB, bags = pcall(ns.GetItemCount, s.item, false)
    local banked = (okA and okB and tonumber(all) and tonumber(bags)) and (all - bags) or 0
    if banked > 0 then return done(string.format("You have %d in your bank: take %s out - the quest only counts what's in your bags.", banked, banked == 1 and "it" or "them"), C.gold) end
  end
  if status == "blocked" then
    return done("This quest isn't in your log. Accept it first, or skip - its later steps go too.", C.bad)
  elseif status == "notready" then
    local left = {}
    local q = ns.State.Quest(s.q)
    for _, o in ipairs(q and q.objectives or {}) do if not o.finished then left[#left + 1] = o.text end end
    -- (one objective by its words; several counted - a list of them on the card is a wall of text, the quest log has them)
    return done("Not finished: " .. (#left == 1 and left[1] or #left > 1 and (#left .. " objectives left") or "objectives left"), C.warn)
  elseif status == "later" and ns.Engine.NotYet(i) == "objectives" then
    -- a hand-in whose work (no place in the quest data) you skipped: it comes back when the quest is ready
    return done("Finish this one as you go. It comes back when it's ready.", C.sub)
  elseif status == "later" then
    return done("Finish it inside the dungeon next time you run it.", C.sub)
  elseif status == "wait" then
    -- (training: the trainer has nothing for you below the stop's level - not "not offered", a quest's words)
    local tl = s.k == "train" and ns.Engine.TrainFrom and ns.Engine.TrainFrom(i)
    if tl then return done(string.format("Nothing to learn until level %d.", tl), C.warn) end
    -- the level it opens at, as the engine reads it (its level, red to you, a training level: Engine.NotYet)
    local why, _, lv = ns.Engine.NotYet(i)
    if why ~= "level" then lv = nil end
    if not lv and s.q and ns.QUEST_PRE and ns.QUEST_PRE[s.q] then
      local pre = ns.QUEST_PRE[s.q]
      for _, q in ipairs(pre.g or pre.s or {}) do
        if not ns.State.IsCompleted(q) then
          local n = ns.Engine.QuestName and ns.Engine.QuestName(q) or ("quest " .. q)
          return done("Needs " .. n .. " handed in first. It comes back then.", C.warn)
        end
      end
    end
    return done(lv and string.format("Needs level %d.", lv) or "Not offered yet.", C.warn)
  elseif s.k == "accept" and (status == "full" or ns.State.LogCount() >= ns.State.MaxLog()) then
    -- (its escort or elites matter once there is room: then they are the line; now they are in the "?")
    return done(string.format("Quest log full (%d/%d) - hand in or abandon something first.", ns.State.LogCount(), ns.State.MaxLog()), C.bad)
  elseif s.k == "bonus" and (s.where or "") ~= "" then
    return done(s.where, C.sub)
  elseif ns.Drops and ns.Drops.Note(s) then
    -- the quest item drops far less than the plan assumed (Forever changed some rates)
    return done(ns.Drops.Note(s), C.warn)
  end
  local trip = ns.Engine.TravelFor and ns.Engine.TravelFor(s)
  if not trip and s.k == "fly" and s.to and not s.boat and ns.Engine.TravelPlan then
    -- from the flight paths you actually have, not the planner's guess
    local plan = ns.Engine.TravelPlan(s)
    local dest = s.dest or s.text or "there"
    local where = plan and plan.stop and (plan.stop.npc or plan.stop.name) or nil
    if not plan then return done("You have the " .. dest .. " flight path - fly there.", C.sub)
    elseif plan.ride and ns.Engine.KnowsFlightIn(dest) then return done("Ride there - " .. (where or "your first stop") .. " is " .. (plan.yards and Style.Distance(plan.yards) or "close") .. " away, quicker than flying.", C.sub)
    elseif plan.via then return done("No " .. dest .. " flight path yet: fly to " .. plan.viaName .. ", then ride the rest (the arrow takes over when you land).", C.warn)
    else return done("Ride there" .. (where and (" - " .. where .. " is the first stop") or "") .. " (no closer flight path you know).", C.sub) end
  end

  -- the trip there (the step is in another zone): its first leg's flight path to pick up and what the leg warns of
  local l1 = trip and (trip.legs or { trip })[1]
  local fpLine, hostile, legExtra
  if l1 then
    if l1.fp and l1.fp.npc then
      fpLine = "Get the flight path from " .. l1.fp.npc .. " first" .. ((l1.fp.here and l1.fp.yd) and (" (" .. Style.Distance(l1.fp.yd) .. ")") or " (on the way)")
    end
    local extra = ns.Travel.LegExtra(l1)
    extra = extra and (extra:sub(1, 1):upper() .. extra:sub(2) .. ".")
    if l1.hostile then hostile = extra else legExtra = extra end
  end
  -- (the planner's "Fly, or ride if there is no flight path yet.": the live trip replaces it; "Board the boat" is done
  -- once you are on it)
  if own and trip then own = own:gsub("^Fly, or ride[^.]*%.%s*", ""); if own == "" or (trip.how == "aboard" and s.boat) then own = nil end end
  -- 2. safety
  -- (the leg's other words - "sit tight", what a shortcut gains: the line when nothing else is, else in the "?")
  local function noExtra() if legExtra then add(legExtra) end end
  if safe then noExtra(); if fpLine then add(fpLine, GOLD_MORE) end; if hostile then add(hostile, WARN_MORE) end; return done(safe, C.warn, true, false) end
  if ownWarn then noExtra(); if fpLine then add(fpLine, GOLD_MORE) end; if hostile then add(hostile, WARN_MORE) end; return done(own or ownWarn, C.warn, false, true) end
  if hostile then noExtra(); if fpLine then add(fpLine, GOLD_MORE) end; return done(hostile, C.warn) end
  -- 3. a flight path first
  if fpLine then noExtra(); return done(GOLD .. fpLine .. "|r", C.sub) end
  -- 4. one plain line
  local ground, gk = nil, nil
  if not ns.Engine.finishNow and ns.Explain and ns.Explain.Ground then ground, gk = ns.Explain.Ground(i) end
  if ground and ns.Explain.ON_FACE[gk] then noExtra(); return done(GOLD .. ground .. "|r", C.sub) end
  if l1 and not headTrip then noExtra(); return done(ns.Travel.LegSay(l1) .. ".", C.sub) end
  if legExtra then return done(legExtra, C.sub) end
  if own then return done(own, C.sub, false, true) end
  return done(nil, C.sub)
end
-- the card's words its face left out for the "?" (Card.StepNote), for step s when it is the card's
function Card.More(s) local m = Card.more; return (m and s and m.s == s) and m.lines or nil end

-- A quest the plan has earlier, taken up again because it still pays here (Next.IsBehind): a bare "Accept Active
-- Ingredient" read as the plan jumping back (a report: on the way out of Dustwallow to Searing Gorge). Say it is a side
-- quest, what the whole quest takes, and what comes after: "Side quest first: ~12 min, +2.8k XP. Then: To Searing Gorge"
function Card.SideQuestNote(i)
  local planned = ns.Engine.planned
  if not (planned and i ~= planned and ns.Next and ns.Next.IsBehind and ns.Next.IsBehind(i)) then return nil end
  local list = BeelineData and BeelineData.steps
  local s, p = list and list[i], list and list[planned]
  if not (s and s.q and p) then return nil end
  -- its work still to do (the planner's seconds), a minute a stop
  local sec = 0
  for k = 1, #list do
    local t = list[k]
    if t.q == s.q and ns.Engine.Status(k) == "todo" then sec = sec + 60 + ((t.k == "obj" and tonumber(t.work)) or 0) end
  end
  local L = (UnitLevel and UnitLevel("player")) or 1
  local xp = ns.QuestXp and ns.QuestXp(s.q, L)
  if not xp and tonumber(s.level) and ns.Engine.QuestXP then xp = ns.Engine.QuestXP(tonumber(s.level), L) end
  local bits = { string.format("~%d min", math.max(1, math.floor(sec / 60 + 0.5))) }
  if xp and xp >= 100 then bits[#bits + 1] = "+" .. (xp >= 1000 and string.format("%.1fk", xp / 1000) or tostring(math.floor(xp))) .. " XP" end
  return "|cffffd100Side quest first: " .. table.concat(bits, ", ") .. ".|r Then: " .. plain((Card.Describe(p)))
end

-- "A few in Hillsbrad Foothills too (16 there) - the plan farms the bigger group here" for an objective step whose
-- mobs also stand, fewer of them, where the quest is given or handed in
function Card.AlsoNote(s)
  if not (s and s.k == "obj" and type(s.also) == "string") then return nil end
  local zone, n = s.also:match("^(.-):(%d+)$")
  if not zone or zone == s.zone then return nil end
  return string.format("|cff8e99adA few in %s too (%s there) - the plan farms the bigger group%s|r", zone, n, s.zone and (" in " .. s.zone) or " here")
end

-- The footer line: when you leave this zone and for where - "Next zone: Duskwood, after 4 quests here" (not plan
-- levels, which a player can't act on). Empty on a travel step (the card's own lines say where it goes and why) and
-- on a dungeon route; "Last zone on this plan" when nothing comes after.
-- on a dungeon route: which of its three parts you're in - "Pick up 3/4 > Run > Hand in", the part you're on lit
function Card.DungeonPhase(i)
  local list = steps()
  local run
  for k, s in ipairs(list) do if ns.Engine.RunDungeon(s) then run = k; break end end
  if not run then return "" end
  -- the dungeon's own quests: the ones handed in after the run
  local main, have = 0, 0
  for k = run + 1, #list do
    local s = list[k]
    if s.k == "turnin" and s.q and s.q > 0 then
      main = main + 1
      if ns.State.OnQuest(s.q) or ns.State.IsCompleted(s.q) then have = have + 1 end
    end
  end
  local part = (not i or i < run) and 1 or (i == run and 2) or 3
  local gold, dim = "|cffffd25a", "|cff8a93a6"
  local function lit(n, text) return (n == part and gold or dim) .. text .. "|r" end
  local left = 0
  if part == 3 then for k = run + 1, #list do local s = list[k]; if s.k == "turnin" and s.q and not ns.State.IsCompleted(s.q) then left = left + 1 end end end
  return lit(1, string.format("1 Pick up %d/%d", have, main)) .. dim .. "  >  |r" .. lit(2, "2 Run") .. dim .. "  >  |r" .. lit(3, part == 3 and string.format("3 Hand in (%d left)", left) or "3 Hand in")
end

function Card.FooterText(i)
  local data = BeelineData
  if data and data.dungeon and not data.special then return Card.DungeonPhase(i) end
  -- (clearing your log at 60: what is left, counts and places - ClearLog.lua)
  if ns.Engine.finishNow and ns.ClearLog then return ns.ClearLog.LeftText() end
  local s = i and steps()[i]
  if not (s and s.zone and data and not data.dungeon and ns.Engine.ZonesAhead) then return "" end
  -- (the card showing a stop pulled forward out of the plan's order: count from the plan's own next step, so the
  -- footer agrees with Where to?)
  local base = (i == ns.Engine.Shown() and ns.Engine.planned) or i
  local bs = steps()[base] or s
  local z = ns.Engine.ZonesAhead(base, 2, true) -- (of the next zone, only its name)
  local here, nxt = z[1], z[2]
  if not (here and here.zone == bs.zone) then return "" end
  if not nxt and data.zoneRoute then
    local nz = ns.PlannedNextZone and ns.PlannedNextZone()
    if nz then local n = here.quests or 0; return "Then " .. Style.ShortZone(nz) .. " (your plan)" .. (n > 0 and string.format(", after %d quest%s here", n, n == 1 and "" or "s") or "") end
  end
  if not nxt then return "Last zone on this plan" end
  local n = here.quests or 0
  return "Next zone: " .. Style.ShortZone(nxt.zone) .. (n > 0 and string.format(", after %d quest%s here", n, n == 1 and "" or "s") or "")
end
