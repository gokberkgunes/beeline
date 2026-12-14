-- Run from the repository root: lua tests/engine_plans.lua
-- Engine regressions found by the simulator, checked on the real plans at the step where they occurred.
-- Each case loads a fresh simulated world (tools/simulator/world.lua).
local world = dofile("tools/simulator/world.lua")
local failed = 0
local function test(name, run)
  local ok, err = pcall(run)
  if not ok then failed = failed + 1 end
  print(ok and "PASS" or "FAIL", name, err or "")
end
local function load(opts)
  local base = { from = 1, cap = 25, completed = {}, log = {}, taxi = {}, spells = {} }
  for k, v in pairs(opts) do base[k] = v end
  return world(base)
end
local function status(p, i)
  local v
  p.ns.Engine.ReadPass(function() v = p.ns.Engine.Status(i) end)
  return v
end

test("a follow-up waits while its prerequisite's pick-up is still to do", function()
  -- gnome mage, Riverglades: A Feast for Buzzards (95983) is picked up at 1216 and handed in at 1220;
  -- Song of the Strider (95984, step 1222) needs it. The live solve could pass 1216 by with a full log
  -- and then send the player to 1222, where the giver has nothing.
  local p = load({ plan = "gnome-mage", from = 1211, level = 39, cap = 40 })
  local S = p.ns.State
  assert(p.steps[1216].q == 95983 and p.steps[1222].q == 95984, "plan steps moved")
  assert(not S.OnQuest(95983) and not S.IsCompleted(95983))
  assert(status(p, 1222) == "wait", status(p, 1222))
  p:apply(1216)
  p.log[95983].complete = true
  p:apply(1220)
  assert(status(p, 1222) == "todo", status(p, 1222))
end)

test("a trip can end in a zone above your level", function()
  -- skyborne druid at 13 on Zephras Isle, sent to Alfina Nightgaze in Alterac Mountains (a level 30 zone),
  -- 570 yd from the Dalaran skyship: the target's own zone may be entered however far from the network.
  local p = load({ plan = "skyborne-druid", from = 191, level = 13 })
  local T, s = p.ns.Travel, p.steps[192]
  assert(s.m == 1416, "plan step moved")
  local legs = T.Plan({ m = p.m, x = p.x, y = p.y }, { m = s.m, x = s.x, y = s.y }, {})
  assert(legs and #legs > 0, "no route")
  -- other dangerous zones on the way still keep the rule: Alterac stays closed as a pass-through
  assert(T.DangerHere(1416, "alliance", 13) == 1416)
end)

test("the card holds for a level close by instead of running through the plan's trips", function()
  -- human warrior 4 in Elwynn Forest who skipped five quests: what is left there waits for level 5, and the plan's
  -- next steps are its trips (Stormwind, Loch Modan, Darkshore ... Ashenvale, where a 4 has no way in). The card stays
  -- on the first quest that waits (the player kills what is around them) and the trip holds.
  local p = load({ plan = "human-warrior", from = 42, level = 4, completed = { 2158 }, skip = { 62, 60, 47, 99127, 99143 } })
  local E = p.ns.Engine
  E.ReadPass(E.RefreshInner)
  local s = p.steps[E.current]
  assert(s.q == 85 and s.k == "accept", "card on " .. tostring(s.k) .. " " .. tostring(s.q or s.dest))
  assert(E.levelHold and E.levelHold.k == "fly", "no trip held")
  -- at 5 the quests are open and the card runs on as before
  p.level = 5
  E.ReadPass(E.RefreshInner)
  assert(not E.levelHold, "still holding at 5")
end)

test("a used-up plan below 60 sends you back to the quests in your log", function()
  -- undead warlock 59 at the end of the plan, still holding Chillwind Horns (4809) and Threat of the Winterfall (5082),
  -- picked up in Winterspring at 53 and passed by the plan's join: they are the work, not "route complete".
  local n
  do
    BeelineStarter = BeelineStarter or {}
    dofile("addon/Beeline_Starter_undead_warlock/Plan.lua")
    BeelineStarter["undead-warlock"]()
    n = #BeelineRoutes[1].steps
  end
  local p = load({ plan = "undead-warlock", from = n, level = 59 })
  local E, S = p.ns.Engine, p.ns.State
  p:apply(n); p.log[p.steps[n].q] = nil
  for _, q in ipairs({ 4809, 5082 }) do S.completed[q] = nil; p:accept(q) end
  for i, s in ipairs(p.steps) do if s.q == 4809 or s.q == 5082 then p.ns.char.manualDone[E.Key(i)] = nil end end
  E.StateChanged()
  E.ReadPass(E.RefreshInner)
  local s = E.current and p.steps[E.current]
  assert(s and (s.q == 4809 or s.q == 5082), "card on " .. tostring(s and (s.k .. " " .. tostring(s.q))))
  assert(not E.planDone, "route complete with quests in the log")
end)

test("a flight path stays on the route when the quests around it are done", function()
  -- human warrior 9 who did the Stormwind errands' neighbours out of order: the steps after Dungar Longdrink (step 92,
  -- the Stormwind flight path) read done, and the "went ahead" rule passed the flight path too - every later trip to
  -- Stormwind then went by Darkshire
  local p = load({ plan = "human-warrior", from = 100, level = 9 })
  local E, S = p.ns.Engine, p.ns.State
  local s = p.steps[92]
  assert(s.k == "fp" and s.npc == "Dungar Longdrink", "plan step moved")
  for name in pairs(S.knownTaxi) do if name:find("^Stormwind") then S.knownTaxi[name] = nil end end
  p.ns.char.manualDone[E.Key(92)] = nil
  E.StateChanged()
  assert(status(p, 92) == "todo", status(p, 92))
end)

test("a flight path close by that you don't have goes on the route", function()
  -- orc warrior 31 just off the boat in Booty Bay: Grom'gol's flight master (Thysta) is in the same zone, a few minutes
  -- from the route, and the plan has no step for it. It goes on the route at once; once known, nothing is added.
  local p = load({ plan = "orc-warrior", from = 734, level = 31 })
  local E, S, T = p.ns.Engine, p.ns.State, p.ns.Travel
  assert(p.m == 1434, "not in Stranglethorn: " .. tostring(p.m))
  assert(not T.KnowsFlightPoint(1434, "Thysta"), "Grom'gol already known")
  local n = #p.steps
  E.ReadPass(E.RefreshInner) -- (the first refresh puts the card on a step: a stop goes in relative to it)
  E.ReadPass(E.RefreshInner)
  local found
  for i, s in ipairs(p.steps) do if s.k == "fp" and s.npc == "Thysta" and s.inserted then found = i end end
  assert(found and #p.steps == n + 1, "no Grom'gol stop added")
  assert(E.Status(found) == "todo", E.Status(found))
end)

test("a bind stays on the route when the inn you are bound at comes again later", function()
  -- Crossroads at 12 and again at 18. The second visit must not cause
  -- the engine to skip the intervening Silverpine bind.
  local p = load({ plan = "tauren-druid", from = 270, level = 16 })
  local first, middle, last = p.steps[133], p.steps[274], p.steps[371]
  assert(first.npc == "Innkeeper Boorand Plainswind" and last.npc == first.npc, "plan steps moved")
  assert(middle.k == "bind" and middle.npc == "Innkeeper Bates", "missing Silverpine bind")
  assert(p.ns.Engine.BoundAt(first, GetBindLocation()), "not bound at Crossroads")
  assert(status(p, 274) == "todo", status(p, 274))
end)

-- the dwarf warrior's first visit to Ironforge at 11 (plan step 139: the flight in), before Thelsamar Blood Sausages
-- (418: 3 each of Spider Ichor, Bear Meat and Boar Intestines, farmed in Loch Modan right after)
local function ironforge(opts)
  local o = { plan = "dwarf-warrior", from = 140, level = 11 }
  for k, v in pairs(opts or {}) do o[k] = v end
  local p = load(o)
  local E = p.ns.Engine
  assert(p.m == 1455, "not in Ironforge: " .. tostring(p.m))
  E.ReadPass(E.RefreshInner)
  E.ReadPass(E.RefreshInner)
  local found
  for i, s in ipairs(p.steps) do if s.k == "ah" then found = i end end
  return p, found
end

test("quest items the auction house sells go on a stop at the auctioneer", function()
  local p, at = ironforge()
  local E, s = p.ns.Engine, p.steps[at or 0]
  assert(s, "no auction house stop")
  assert(s.m == 1455 and s.npc and s.npc:find("^Auctioneer "), tostring(s.npc))
  local bear
  for _, it in ipairs(s.items) do if it[1] == "Bear Meat" then bear = it end end
  assert(bear and bear[3] == 3, "no Bear Meat on the list")
  -- on this visit: before the route's next trip out of Ironforge
  for j = E.current + 1, at - 1 do assert(not E.IsTrip(p.steps[j]), "put after a trip, at " .. at) end
  assert(status(p, at) == "todo", status(p, at))
  -- bought: the stop is done, and taking the quest finishes its collecting steps
  p:apply(at)
  assert(status(p, at) == "done", status(p, at))
  local take
  for i, t in ipairs(p.steps) do if t.k == "accept" and t.q == 418 then take = i end end
  p:apply(take)
  for _, j in ipairs(E.ObjStepsOf(418)) do assert(status(p, j) == "done", "step " .. j .. " " .. status(p, j)) end
end)

test("no auction house stop when buying is off, or for what you carry", function()
  local _, at = ironforge({ noah = true })
  assert(not at, "a stop with buying off")
  local p = load({ plan = "dwarf-warrior", from = 140, level = 11 })
  for _, id in ipairs({ 3173, 3172, 3174 }) do p.bags[id] = 3 end
  local want = p.ns.Engine.ShoppingList(140)
  for _, it in ipairs(want) do assert(it[1] ~= "Bear Meat" and it[1] ~= "Spider Ichor", it[1] .. " listed though carried") end
end)

test("the long return uses the intended inn when the stone is ready", function()
  -- Look up the original trip ID before seeding. Bind edits change positions.
  local function check(plan, id, level, innMap)
    local starter = load({ plan = plan })
    local from
    for i, s in ipairs(starter.steps) do if s.id == id then from = i; break end end
    local p = load({ plan = plan, from = assert(from, plan), level = level })
    local inn = p.ns.Travel.HearthInn()
    assert(inn and inn.m == innMap, plan .. " bound on " .. tostring(inn and inn.m))
    local trip = p.ns.Engine.TravelFor(p.steps[from])
    assert(trip and trip.legs and trip.legs[1] and trip.legs[1].how == "hearth", plan .. " missed the return")
    p.readyAt = p.now + 60
    assert(not p.ns.Travel.HearthInn(), plan .. " stone offered during cooldown")
  end
  check("human-warrior", 840, 31, 1431) -- Darkshire for Stranglethorn
  check("gnome-mage", 2097, 52, 1444) -- Feralas from Ironforge
  check("tauren-druid", 2265, 55, 1423) -- Light's Hope from Winterspring
end)

assert(failed == 0, failed .. " regression(s)")
