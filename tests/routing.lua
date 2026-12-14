-- Run from the repository root with lua tests/routing.lua. Distances are in yards.
local function noop() end
local maps = { GetWorldCoordinatesFromZone = function(_, x, y, m) return x * 5000, y * 5000, m == 3 and 2 or 1 end }
function LibStub() return maps end
function UnitLevel() return 20 end
local ns = {
  On = noop, OnFreshSession = noop, MaybeYield = noop, Call = pcall, Is = function() return false end,
  char = {}, FLIGHT = {}, Jobs = {}, Engine = { _planIndex = function() return { idx = {} } end, IsTrip = function(s) return s.k == "fly" or s.k == "hearth" end,
    Status = function() return "todo" end },
  Util = { MapName = tostring, WPos = function(s) return s.w end },
  TravelData = { RIDE = 7, TOWN_WALK = 300, DANGER_ABOVE = 4, DOCKS = {}, BOATS = {}, GATES = {}, ZONE_MIN = {},
    NET = { nodes = { { m = 1, x = .8, y = .1, id = "ridge", kind = "town" } },
      walkEx = { G = 2, UNIT = 32, maps = { [1] = { ridge = "AA+" } } } } }
}
local function loadModule(name)
  assert(loadfile("addon/Beeline/" .. name .. ".lua"))("Beeline", ns)
end
loadModule("State")
local S = ns.State
S.MySide = function() return "alliance" end
S.MyClass = function() return "ROGUE" end
S.Position = function() return 1, .1, .1 end
ns.RideWord = function() return "Walk" end
ns.HearthCooldown = function() return 100 end
loadModule("Travel")
loadModule("Horizon")
loadModule("Engine/Trips")
loadModule("Next")
local T, N, E = ns.Travel, ns.Next, ns.Engine
local failed = 0
local function test(name, run)
  local ok, err = pcall(run)
  if not ok then failed = failed + 1 end
  print(ok and "PASS" or "FAIL", name, err or "")
end
local function point(m, x)
  return { m = m, x = x, y = .1, w = { x * 5000, 500, 1 } }
end

test("ground planner respects the ridge used by the quest solver", function()
  local a, b = point(1, .4), point(1, .6)
  local walk = T.WalkYd(a, b)
  local _, secs = T.Plan(a, b, { ground = true })
  assert(walk > 2500 and math.abs(secs * T.Speed() - walk) < .01, secs * T.Speed())
end)

test("opening the flight map replaces guesses even at unchanged count", function()
  S.knownTaxi = { Old = "guess" }
  local original = E.TravelForUncached
  E.TravelForUncached = function() return next(S.knownTaxi) end
  local step = {}
  local before = E.TravelFor(step)
  local nodes = { { name = "New", kind = "CURRENT" } }
  assert(S.TaxiMapSeen(nodes))
  local after = E.TravelFor(step)
  E.TravelForUncached = original
  assert(before == "Old" and after == "New", after)
  assert(not S.TaxiMapSeen(nodes))
end)

-- Inspect the private cost function used by RejoinLoses and Horizon without exporting test hooks in the addon.
local function upvalue(fn, key)
  for i = 1, 100 do
    local name, value = debug.getupvalue(fn, i)
    if name == key then return value end
  end
  error(key)
end
local cost = upvalue(N.RejoinLoses, "travelSecs")
test("a far camp cannot inflate a nearer camp's price in the same zone", function()
  local original = T.Plan
  T.Plan = function(_, b) return {}, b.x * 1000 end
  local from = point(1, .01)
  local far, near = cost(from, point(2, .9)), cost(from, point(2, .3))
  T.Plan = original
  assert(far == 900 and near == 300, near)
end)

test("a clocked route reserves space for required quests", function()
  local plan = { id = 1, load = 1, plan = 1, R = 10 }
  local extra = { id = 2, load = 1, prize = 500 }
  local r = ns.Horizon.Solve({ stops = { plan, extra }, clock = {}, load = 24, cap = 25,
    travel = function() return 1 end })
  assert(#r.seq == 1 and r.first == plan, #r.seq)
end)

test("a village pickup before leaving requires a free slot", function()
  local a, b = point(1, .8), point(1, .11)
  a.k, a.q, b.k, b.q = "accept", 1, "accept", 2
  assert(N.PickupFirst({a, b}, 1, 1, 500, 500, 1) == 2)
  assert(not N.PickupFirst({a, b}, 1, 1, 500, 500, 1, function() return false end))
end)
test("no flight or ride across an ocean without a crossing", function()
  local step = point(3, .5)
  step.k, step.zone = "turnin", "Overseas"
  local trip = E.TravelForUncached(step)
  assert(trip and trip.how == "unreachable" and not trip.m, trip and trip.how)
end)

test("a hearth discount cannot leak into a trip without the stone", function()
  local original = T.Plan
  T.Plan = function(_, _, opts) return {}, opts and opts.hearth == false and 600 or 100 end
  local a, b = point(1, .1), point(2, .7)
  local allowed, blocked = cost(a, b, true), cost(a, b, false)
  T.Plan = original
  assert(allowed == 100 and blocked == 600, blocked)
end)

test("hand-ins release slots and required objectives stay in order", function()
  for _, clock in ipairs({false, true}) do
    for load = 22, 25 do
      local stops = {
        { id = 1, load = 1, plan = 1 }, { id = 2, plan = 2, needs = {1} },
        { id = 3, load = -1, plan = 3, needs = {1,2} }, { id = 4, load = -1, plan = 4 },
        { id = 5, load = 1, prize = 500 }, { id = 6, load = 1, prize = 400 },
      }
      local r = ns.Horizon.Solve({ stops = stops, clock = clock and {} or nil, load = load,
        travel = function() return 1 end })
      local seen, n = {}, load
      for _, stop in ipairs(r.seq) do
        assert(not seen[stop.id])
        for _, dep in ipairs(stop.needs or {}) do assert(seen[dep]) end
        seen[stop.id] = true
        n = n + (stop.load or 0)
        assert(n <= 25)
      end
      for i = 1, 4 do assert(seen[i]) end
      if load <= 23 then assert(seen[5] and seen[6]) end
    end
  end
end)
test("batch ready hand-ins and available pickups before leaving a hub", function()
  local function step(k,q,x)
    local s = point(1,x)
    s.k,s.q=k,q
    return s
  end
  local list = {{k="fly"},step("accept",2,.1),step("accept",3,.101),
    step("turnin",4,.104),step("turnin",5,.1),step("accept",6,.15)}
  local c = {list=list, planned=1, here={1,.1,.1}, px=500, py=500, pinst=1,
    E={Status=function() return "todo" end, Available=function(j) return j~=2 end},
    St={QuestReady=function(q) return q==4 end}, roomInLog=true, fits=N.FitsAny}
  assert(N.HubStop(c,1)==4,"nearby ready hand-in should free a slot first")
  c.roomInLog=false
  assert(N.HubStop(c,1)==4)
  c.St.QuestReady=function() return false end
  assert(not N.HubStop(c,1),"no pickups with a full log")
  c.roomInLog=true
  c.fits=function() return false end
  assert(not N.HubStop(c,1),"respect reserved slots")
  c.fits=N.FitsAny
  assert(N.HubStop(c,1)==3,"skip locked pickup and unfinished hand-in")
  c.C={trip=list[1],started=true}
  assert(not N.HubStop(c,1),"do not reverse an active trip")
  c.C={trip={k="fly"},started=true}
  assert(N.HubStop(c,1)==3,"previous trip must not suppress the next batch")
  list[3].m=2
  assert(not N.HubStop(c,1),"no distant or cross-map pickups")
end)

test("batch only nearby actionable objectives without interrupting work", function()
  local function objective(q,x)
    local s=point(1,x)
    s.k,s.q="obj",q
    return s
  end
  local list={{k="fly"},objective(2,.1),objective(3,.105),objective(4,.102),objective(5,.2)}
  local c={list=list, planned=1, here={1,.1,.1}, px=500, py=500, pinst=1,
    E={Status=function() return "todo" end, Available=function() return true end,
       CanBatchObjective=function(j) return j~=2 end}}
  assert(N.HubStop(c,1)==4,"choose nearest actionable work")
  assert(not N.HubStop(c,3),"keep a nearby recommendation")
  c.C={set={[list[5]]=true},engaged=true}
  assert(not N.HubStop(c,5),"keep active work")
  c.C=nil
  list[4].unknown=true
  list[3].m=2
  assert(not N.HubStop(c,1),"ignore unmapped, distant or cross-map work")
end)

test("flights must save time including both walks to and from the flight masters", function()
  T.FLY, T.FLY_EXTRA, T.FP_NEAR = 22, 25, 400
  T.NET = { nodes = {
    { id = "west", m = 1, x = .1, y = .27, kind = "fp", name = "West" },
    { id = "east", m = 1, x = .5, y = .27, kind = "fp", name = "East" },
  }, edges = {} }
  ns.FLIGHT = { [1] = { { .1, .27, "West", "West" }, { .5, .27, "East", "East" } } }
  ns.FLIGHT_BY = { A = ns.FLIGHT }
  S.TaxiMapSeen({ {name = "West", kind = "CURRENT"}, {name = "East", kind = "REACHABLE"} })
  -- A 357s walk versus two 152s walks and a 116s flight.
  local a,b = point(1,.1),point(1,.5)
  local legs,secs = T.Plan(a,b,{hearth=false})
  local _,walk = T.Plan(a,b,{ground=true})
  assert(secs <= walk and #legs == 1 and legs[1].how == "ride", secs)
  -- The same flight wins when starting and finishing at the flight masters.
  local fast = T.Plan({m=1,x=.1,y=.27},{m=1,x=.5,y=.27},{hearth=false})
  assert(fast[1].how == "fly",fast[1].how)
end)

test("a druid teleport must save elapsed time including the flight back", function()
  S.MyClass = function() return "DRUID" end
  T.SPELLS = { { dock = "moon", class = "druid", say = "Teleport" } }
  T.FLY, T.FLY_EXTRA, T.FP_NEAR = 22, 25, 400
  T.NET = { nodes = {
    { id = "dock-moon", m = 2, x = 1.7, y = .1, kind = "dock" },
    { id = "depart", m = 2, x = 1.7, y = .1, kind = "fp", name = "Moon" },
    { id = "arrive", m = 1, x = .4, y = .1, kind = "fp", name = "Home" },
  }, edges = { { "dock-moon", "depart", 2, 1 } } }
  ns.FLIGHT = { [1] = { { .4, .1, "Home", "Home" } }, [2] = { { 1.7, .1, "Moon", "Moon" } } }
  ns.FLIGHT_BY = { A = ns.FLIGHT }
  S.TaxiMapSeen({ {name = "Home", kind = "CURRENT"}, {name = "Moon", kind = "REACHABLE"} })
  local a, b = point(1, .1), point(1, .4)
  local slow = T.Plan(a, b, { hearth = false })
  assert(slow[1].how == "ride", slow[1].how)
  T.FLY = 60
  local quick = T.Plan(a, b, { hearth = false })
  assert(quick[1].how == "spell" and quick[2].how == "fly", quick[1].how)
end)
assert(failed == 0, failed .. " regression(s)")
