-- What to do next, decided by the live solver (Horizon.lua) over the stops that could come next. The plan scan
-- (Engine.Compute) says which steps are done, waiting or out; this picks, among the next ones you can do and the
-- finished quests whose hand-in is near, the one that makes the whole way from here shortest - and says why when it
-- isn't the plan's next step. Detours (a dungeon group, a trip to town) need no rules: the solve starts from where you
-- are. Design: docs/research/live-routing.md.
local _, ns = ...
local pcall = ns.PCall or pcall -- (a job never pauses under it: Core.lua)
local Next = {}
ns.Next = Next
local HBD = LibStub("HereBeDragons-2.0")

Next.WINDOW = 14        -- planned stops the solve looks at
Next.SCAN = 90          -- steps scanned for them
Next.HERE_YD = 250      -- yards: a town's pick-up this close to you comes before heading out (Next.PickupFirst)...
Next.HERE_FAR = 600     -- ...and the plan's visit there ends at a step this far (Next.PickupFirst, Next.ReturnHere)
Next.NEAR_READY = 500   -- yards: finished quests further than this are left to the plan (a bound on the candidates: Next.Prize decides)
Next.MARGIN = 40        -- seconds: a new pick must beat keeping the current one by this much (no flip-flopping)
Next.PASS_NEAR = 40     -- yards: a stop this close is an interrupt (said at once, no margin) - you are at its NPC
Next.AT_GIVER = 25      -- yards: standing at this quest-giver - the plan's work they have for you now comes first (Next.AtGiver)
Next.SAME_PLACE = 200   -- yards: the card's stop and a new pick this close together: the order is yours, the card stays
Next.CARRY = 30         -- seconds: what carrying a finished quest costs (a log slot, the risk it goes gray)
Next.BEHIND_YD = 2000   -- yards: a pick-up the built-in plan passed as behind you, this close, is a candidate (Next.Prize decides)
Next.BEHIND_MAX = 6     -- ...the nearest this many
Next.BEHIND_KEEP = 2    -- ...and the one on the card stays one out to this many times BEHIND_YD (no flipping as you walk)
Next.HOLD_NEAR = 400    -- yards: a prize this close can come before the plan's trip or grind step
Next.ADDED_HOLD = 1500  -- yards: a stop the route only took in stands as the plan's step only this near you (Next.AddedFar)
Next.BEHIND_WORK = 150  -- seconds: an objective's work and the way to it, for a step that doesn't carry the planner's (s.work)
Next.DISMISS_SECS = 900 -- "not now" on a while-you're-here stop: its quest stays off the card for this long (Next.Dismiss)
Next.dismissed = {}      -- "q:<quest>" (or a step key, for a step with no quest) -> { t = time(), m, inst, lvl, prog } (ns.char.notNow)
Next.RESOLVE = 2        -- seconds: re-solve at least this often while things change
Next.SERVICE = { accept = 8, turnin = 10, obj = 90, fp = 15, ah = 90, train = 40, bind = 15, ["goto"] = 5 }
-- (a "go to" step - a dungeon run, a place to be - is a commitment, not a stop to fit in: it stays where the plan has it)
Next.KIND = { accept = true, turnin = true, obj = true, fp = true, train = true, bind = true }
-- what a vendor visit is worth by free bag slots (seconds): at 0 every kill's loot is lost
Next.BAG_PRIZE = { [0] = 900, [1] = 500, [2] = 300, [3] = 200, [4] = 120, [5] = 80, [6] = 50 }

function Next.Enabled() return ns.db and ns.db.smartNext ~= false end
-- the special rules on top of the solve, each one switch (measured with the pick audit: tools/pick-audit.js --addon)
Next.rules = { objectives = true, hub = true, readyFirst = true, behindTravel = true, behindAhead = true, localBlock = true, visitNear = true, visitHere = true, pickupFirst = true, returnPickup = true, behind = true, belowFloor = true, ownAtFrom = true,
  commit = true, atGiver = true } -- (commit: Next.commit, the card holds the work it shows - docs/research/live-routing.md;
  -- atGiver: Next.AtGiver, the plan's work at the quest-giver you stand at first)

local wpos = ns.Util.WPos
local isTrip = ns.Engine.IsTrip
Next._wpos = wpos

-- seconds from place a to place b ({ w = {x, y, inst}, m, x, y }): a straight line at your speed (OFFNET for the way
-- round things); far or across the sea, the trip planner's estimate (~30 ms a search), asked once per place you set out
-- from and destination cell - nearby stops add the walk from the first. "From" is a plan step or
-- your spot to the nearest 250 yd. Remembered until you learn a flight path, mount up or level (priceSig).
local function speedNow() return (ns.Travel and ns.Travel.Speed and ns.Travel.Speed()) or 7 end
local OFFNET = ns.Travel.OFFNET -- (a straight line's yards count this much longer: Travel.WalkSecs)
-- what a remembered trip or price depends on besides the plan: known flight paths, speed, level (the trip planner
-- avoids zones far above you). Taken once per solve (Next.Pick); outside a solve, each call.
local sigNow
-- (and your hearthstone: ready and where it takes you - a trip from where you stand may start with it)
local function hearthSig()
  local inn = (ns.HearthCooldown and ns.HearthCooldown()) == 0 and ns.Travel.HearthInn and ns.Travel.HearthInn()
  return inn and (inn.m .. "," .. inn.x .. "," .. inn.y .. "," .. ns.Travel.HearthValue()) or "-"
end
local function priceSig()
  return sigNow or (ns.State.taxiGen .. ":" .. speedNow() .. ":" .. ((UnitLevel and UnitLevel("player")) or 1) .. ":" .. hearthSig())
end
-- Keep the two prices separate. Rejoining is evaluated before the solver gathers nearby
-- work, so it must never inherit the previous solve's decision about the hearthstone.
local NO_HEARTH = { hearth = false }
local zoneMemo, zoneTaxi, startKeys = setmetatable({}, { __mode = "k" }), nil, 0
local function travelSecs(a, b, hearth)
  local wa, wb = a.w, b.w
  if not (wa and wb) then return 600 end
  local speed = (ns.Travel and ns.Travel.Speed and ns.Travel.Speed()) or 7
  local function straight(p, q) return math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) * OFFNET / speed end
  -- (the same zone, or near: the walk. Within a zone the trip planner nearly always says "walk" too - asked for every
  -- far stop in a big zone it was 1,500 of 1,650 searches in a simulated 600 steps; a flight across one zone is the
  -- card's own shortcut check, Travel.Shortcut)
  if wa[3] == wb[3] then
    local yd = math.sqrt((wa[1] - wb[1]) ^ 2 + (wa[2] - wb[2]) ^ 2)
    -- (on one map, the walk round where its walks say the line is far too short: Travel.WalkYd - Mount Hyjal's summit
    -- from the Tainted Foothills is 933 yd in a line and 4,370 by the road)
    if a.m and a.m == b.m then return ((ns.Travel and ns.Travel.WalkYd and ns.Travel.WalkYd(a, b)) or yd * OFFNET) / speed end
    if yd < 900 or not (ns.Travel and ns.Travel.Plan) then return yd * OFFNET / speed end
  end
  local n = priceSig()
  if zoneTaxi ~= n then zoneMemo = setmetatable({}, { __mode = "k" }); zoneTaxi, startKeys = n, 0 end
  local from = a.st or ("at:" .. tostring(a.m) .. ":" .. math.floor(wa[1] / 250) .. ":" .. math.floor(wa[2] / 250) .. ":" .. tostring(wa[3]))
  -- Camps across a zone may have entirely different approaches. Only share a search
  -- within a 250 yard cell, and never across a map boundary or a change in hearth policy.
  local to = (hearth and "h:" or "n:") .. tostring(b.m) .. ":" .. math.floor(wb[1] / 250) .. ":" .. math.floor(wb[2] / 250) .. ":" .. tostring(wb[3])
  local row = zoneMemo[from]
  local e = row and row[to]
  if e then return e.secs + straight(e.w, wb) end
  local v = 1800 -- (no way known: as good as unreachable for a window)
  if ns.Travel and ns.Travel.Plan and a.m and b.m then
    local ok, legs, secs = ns.Call(ns.Travel.Plan, { m = a.m, x = a.x, y = a.y }, { m = b.m, x = b.x, y = b.y }, not hearth and NO_HEARTH or nil)
    if ok and legs and secs then v = secs end
  end
  do
    if not row then
      -- (places you stood at are kept up to 400, then forgotten: steps are kept as long as the plan is)
      if not a.st then startKeys = startKeys + 1; if startKeys > 400 then zoneMemo = setmetatable({}, { __mode = "k" }); startKeys = 0 end end
      row = {}; zoneMemo[from] = row
    end
    row[to] = { secs = v, w = wb }
  end
  return v
end

-- your XP per second at your level (Engine.XpPerSec; fallback a level per 1.5 h)
local function rate()
  if ns.Engine and ns.Engine.XpPerSec then return ns.Engine.XpPerSec() end
  local need = (UnitXPMax and UnitXPMax("player")) or 10000
  return math.max(1, need / 5400)
end

-- ---------------------------------------------------------------------------------------------------------------
-- Now or later: one price for every stop the solve may take out of the plan's order (a finished quest's hand-in the
-- plan has further on, a stop the route took in, a quest behind you, a later visit to where you are):
--   prize = the least of what it pays (its quest's XP at your rate, less the work still between you and that XP) and
--           what leaving it for later costs (Next.DeferCost: the plan comes back for it - the stop itself, carrying the
--           quest, and the detour from the plan's own way to it there).
-- A stop the plan comes back to is worth that detour and no more; one it never comes back to is worth its XP. A gray
-- quest pays a little either way (Engine.QuestXP).
-- The detour follows the plan's real way, not a straight line between neighbours: within a zone the walk; across
-- zones (Travel.Plan, no hearthstone) the walks at each end of the trip (to the flight master or pier, from where you
-- land); across a plan hearth, the walk before it and the walk from the bound inn.
-- A later pass counts only where the solve would offer the stop then: a hand-in at a hub or where its chain goes on,
-- within Next.NEAR_READY of the way (Next.Pick's rule). Any other stop is done at its own place in the plan or not at all.
-- Independent of where you stand (only plan, flight paths, speed, level): prizes skip the hysteresis (Next.MARGIN), so
-- a prize that moved as you walked would flip the card.
-- ---------------------------------------------------------------------------------------------------------------
Next.DEFER_CELL = 400   -- yards: the grid the plan's way is indexed by
Next.DEFER_ENOUGH = 60  -- seconds: a gap this cheap found among the walks - the far trips needn't be asked
Next.DEFER_FAR = 3      -- trip-planner searches one stop's price may start (the soonest far gaps; remembered ones are free)
-- trip-planner searches (~30 ms each) all the prices of one solve may start (perf: a new flight path forgets every
-- remembered trip). A price still missing a search is asked again next solve, meanwhile taken as "the plan comes by" -
-- a stop is never sent for on a guess.
Next.ASK_PER_PICK = 4
local huge = math.huge
local function yd(p, q) return math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2) end
-- the detour (seconds) of stopping at p on the walk x -> y, and how near that walk comes to p (yards); nil when they
-- aren't in one world
local function segDetour(x, y, p)
  if not (x and y and p) or x[3] ~= p[3] or y[3] ~= p[3] then return nil end
  return math.max(0, yd(x, p) + yd(p, y) - yd(x, y)) * OFFNET / speedNow(), (ns.Travel.SegDist(p[1], p[2], x, y))
end
-- the searches left in this solve (nil: no bound - outside a solve): true takes one
local askLeft
local function mayAsk()
  if askLeft == nil then return true end
  if askLeft <= 0 then return false end
  askLeft = askLeft - 1
  return true
end
Next._askLeft = function(n) askLeft = n end -- (tests: a solve's bound, outside one)
-- The plan's trip between two of its stops (step tables) that are far apart: its seconds, and the walk at each end -
-- D, where it leaves the walk (the flight master, the pier), and P, where it comes back to it (where you land); or
-- ride = true for one long ride. false: no way known. Remembered per pair of steps until the flight paths you know,
-- your speed or your level change (priceSig). ask = false: only what is remembered (nil: not priced yet).
local tripMemo, tripSig = setmetatable({}, { __mode = "k" }), nil
local function farTrip(a, b, ask)
  local sig = priceSig()
  if tripSig ~= sig then tripMemo = setmetatable({}, { __mode = "k" }); tripSig = sig end
  local row = tripMemo[a]
  local e = row and row[b]
  if e ~= nil or not ask then return e end
  e = false
  if ns.Travel and ns.Travel.Plan then
    local ok, legs, secs = ns.Call(ns.Travel.Plan, { m = a.m, x = a.x, y = a.y }, { m = b.m, x = b.x, y = b.y }, { hearth = false })
    if ok and legs and secs then
      e = { secs = secs }
      local function w(m, x, y) if not (m and x and y) then return nil end local wx, wy, wi = HBD:GetWorldCoordinatesFromZone(x, y, m); return wx and { wx, wy, wi } or nil end
      local allRide = true
      for _, l in ipairs(legs) do if l.how ~= "ride" then allRide = false end end
      if allRide then e.ride = true
      else
        -- (the first leg that isn't a ride starts where the walk ends: a flight master or a pier; a teleport has no walk)
        for _, l in ipairs(legs) do if l.how ~= "ride" then if l.how == "fly" or l.how == "boat" then e.D = w(l.sm, l.sx, l.sy) end break end end
        local L = legs[#legs]
        if #legs > 1 and L.how == "ride" then e.P = w(L.sm, L.sx, L.sy) end
      end
    end
  end
  -- (no trip found, in one world: the plan gets there somehow - priced as the ride, not as unreachable; the plan's own
  -- order says it goes)
  local A, B = not e and wpos(a), not e and wpos(b)
  if A and B and A[3] == B[3] then e = { secs = yd(A, B) * OFFNET / speedNow(), ride = true } end
  if not row then row = {}; tripMemo[a] = row end
  row[b] = e
  return e
end
-- seconds the plan takes from its stop a to its stop b (step tables): the walk, or the trip when they are far apart.
-- ask = false: a far trip not priced yet is nil, and true second
local function planSecs(a, b, ask)
  local A, B = wpos(a), wpos(b)
  if not (A and B) then return nil end
  if A[3] == B[3] and a.m == b.m then return ((ns.Travel.WalkYd and ns.Travel.WalkYd(a, b)) or yd(A, B) * OFFNET) / speedNow() end
  if A[3] == B[3] and yd(A, B) < 900 then return yd(A, B) * OFFNET / speedNow() end
  local e = farTrip(a, b, ask ~= false)
  if e == nil then return nil, true end
  return e and e.secs or nil
end

-- The plan's way, indexed: its located stops in order (travel steps are no stops), the gaps between them (with a
-- hearth: walk before it, then from the bound inn; with a boat: its pier ends the walk), and a grid of gaps by the
-- cells their walks pass. A far gap is indexed along the walks to every port of its two maps (Travel.Ports) until its
-- trip is priced, then along its own. Built once per list generation; stops are step tables, so a price survives
-- the plan moving on.
local wayMemo = setmetatable({}, { __mode = "k" })
-- a grid cell's key: a number (a string made for every cell a walk passes was the index's dearest part)
local function cellKey(cx, cy, inst) return ((tonumber(inst) or -1) * 4096 + cx + 2048) * 4096 + cy + 2048 end
local function walkable(a, b) return a.w[3] == b.w[3] and (a.st.m == b.st.m or yd(a.w, b.w) < 900) end
local function way(list)
  local W = wayMemo[list]
  if W and W.gen == (list._gen or 0) then return W end
  W = { gen = list._gen or 0, stops = {}, at = {}, gaps = {}, grid = {}, ver = 0 }
  local trips, bind = {}, nil
  -- (built in the solve's slices: a level-50's plan is ~3,500 steps, and the first price after the plan changed - a
  -- login, a stop added - indexed all of it in one slice of 20-40 ms. A pause here is safe: W is kept only once it is
  -- whole, and only for the list generation it started on)
  for j, s in ipairs(list) do
    if j % 64 == 0 then ns.MaybeYield() end
    if isTrip(s) then trips[#trips + 1] = s
    else
      local w = wpos(s)
      if w then
        local e = { j = j, st = s, w = w }
        local k = #W.stops
        if k > 0 then
          local g = { a = W.stops[k], b = e }
          for _, t in ipairs(trips) do if t.k == "hearth" then g.hearth = bind end end
          -- (a hearth to an inn the plan never bound you at: where it lands isn't known - the trip planner's way)
          if not g.hearth and trips[1] and trips[1].boat then g.pier = wpos(trips[1]) end
          W.gaps[k] = g
        end
        W.stops[k + 1] = e
        if not W.at[s] then W.at[s] = k + 1 end
        if s.k == "bind" then bind = e end
        trips = {}
      end
    end
  end
  local C = Next.DEFER_CELL
  local grid = W.grid
  local function putXY(x, y, inst, k)
    local key = cellKey(math.floor(x / C), math.floor(y / C), inst)
    local c = grid[key]
    if not c then c = {}; grid[key] = c end
    if c[#c] ~= k then c[#c + 1] = k end
  end
  local function put(w, k) putXY(w[1], w[2], w[3], k) end
  -- (a walk across a zone passes the cells between its ends: a stop half way along is on the way)
  local function line(x, y, k)
    put(x, k); put(y, k)
    if x[3] ~= y[3] then return end
    local n = math.floor(yd(x, y) / (C / 2))
    for t = 1, n do putXY(x[1] + (y[1] - x[1]) * t / (n + 1), x[2] + (y[2] - x[2]) * t / (n + 1), x[3], k) end
  end
  W.line = line
  local ports = (ns.Travel and ns.Travel.Ports) or function() return {} end
  local function leg(x, y, k, pier)
    if walkable(x, y) then line(x.w, y.w, k); return end
    put(x.w, k); put(y.w, k)
    if pier then line(x.w, pier, k) else for _, p in ipairs(ports(x.st.m)) do if p[3] == x.w[3] then line(x.w, p, k) end end end
    for _, p in ipairs(ports(y.st.m)) do if p[3] == y.w[3] then line(p, y.w, k) end end
  end
  for k, g in ipairs(W.gaps) do
    if k % 8 == 0 then ns.MaybeYield() end
    if g.hearth then put(g.a.w, k); leg(g.hearth, g.b, k)
    else leg(g.a, g.b, k, g.pier) end
  end
  wayMemo[list] = W
  return W
end

local function serviceOf(s) return (s.k == "obj" and tonumber(s.work)) or Next.SERVICE[s.k] or 15 end
-- the cheaper of two (detour, how near) pairs
local function better(d1, n1, d2, n2) if d1 and (not d2 or d1 <= d2) then return d1, n1 end return d2, n2 end
-- the detour (seconds) of fitting a stop at p into the plan's way from stop x to stop y, and how near that way comes
-- to p (yards); ask: the trip planner may be asked. k: the gap, whose trip's walks are indexed once known.
-- -> seconds, yards; or nil (no fit), and true when the trip wasn't priced yet
local function legDetour(W, k, x, y, p, ask, pier)
  if walkable(x, y) then return segDetour(x.w, y.w, p) end
  local e = farTrip(x.st, y.st, false)
  if e == nil and ask and mayAsk() then e = farTrip(x.st, y.st, true) end
  if e == nil then return nil, nil, true end
  if not e then return nil end
  if e.ride then return segDetour(x.w, y.w, p) end
  local D = pier or e.D
  local g = k and W.gaps[k]
  if g and not g.indexed then
    -- (the trip's own walks, along their length: one may start or end off the two maps - a ride to a flight master)
    g.indexed = true
    if D and D[3] == x.w[3] then W.line(x.w, D, k) end
    if e.P and e.P[3] == y.w[3] then W.line(e.P, y.w, k) end
    W.ver = W.ver + 1
  end
  local d1, n1 = segDetour(x.w, D, p)
  local d2, n2 = segDetour(e.P, y.w, p)
  return better(d1, n1, d2, n2)
end
-- the same for a gap of the way (g: { a, b, hearth = the inn's stop, pier })
local function gapDetour(W, k, g, p, ask)
  if not g.hearth then return legDetour(W, k, g.a, g.b, p, ask, g.pier) end
  -- (before the hearth: the walk to it, and you hearth from there - no way back; after it, the way on from the inn)
  local d1, n1
  if g.a.w[3] == p[3] then n1 = yd(g.a.w, p); d1 = n1 * OFFNET / speedNow() end
  local d2, n2, unpriced = legDetour(W, k, g.hearth, g.b, p, ask)
  local d, n = better(d1, n1, d2, n2)
  return d, n, unpriced
end

-- would the solve offer stop s on a later pass of the plan, off its own place? Only a finished quest's hand-in at a
-- hub or where its chain goes on - within this many yards of you (Next.Pick). nil: only its own place counts.
local isHub, chainsOnHere
local function passReach(list, s)
  if s.k == "turnin" and s.q and (isHub(list, s) or chainsOnHere(list, s)) then return Next.NEAR_READY end
  return nil
end

-- What leaving stop s for later costs, in seconds, when the plan goes on from its step `from`: the stop itself, carrying
-- the quest (Next.CARRY), and the cheapest detour from the plan's own way from there on - at its own place in the plan,
-- or at another pass the plan makes by it where the solve would offer it (passReach). math.huge: the plan never comes
-- by again. behind: a stop the plan has passed for good (a quest behind you) - its own place doesn't count.
local deferMemo = setmetatable({}, { __mode = "k" })
function Next.DeferCost(list, s, from, behind)
  local p = wpos(s)
  if not p then return huge end
  local W = way(list)
  local key = from .. ":" .. priceSig() .. ":" .. tostring(behind)
  local m = deferMemo[s]
  if m and m.key == key and m.W == W and m.ver == W.ver then return m.v end
  local best, whole = huge, true -- (whole: every trip it looked at was priced)
  -- (the first stop of the way at or after `from`)
  local lo, hi = 1, #W.stops + 1
  while lo < hi do local mid = math.floor((lo + hi) / 2); if W.stops[mid].j < from then lo = mid + 1 else hi = mid end end
  local first = lo
  -- its own place in the plan: the gap between its neighbours, with the plan's trips on either side of it (a few
  -- hand-ins at one NPC are each other's neighbours)
  local own = not behind and W.at[s]
  if own and (W.stops[own].j > from or (Next.rules.ownAtFrom and W.stops[own].j == from)) then
    local a, b = W.stops[own - 1], W.stops[own + 1]
    local d, unpriced, _n
    if tonumber(s.dt) and Next.useClock then
      -- (the plan's own detour there, from its clock: tools/plan-clock.js - no trip to price)
      d = tonumber(s.dd) or 0
    elseif a and b then
      local g1, g2 = W.gaps[own - 1], W.gaps[own]
      d, _n, unpriced = gapDetour(W, nil, { a = a, b = b, hearth = g1.hearth or g2.hearth, pier = g1.pier or g2.pier }, p, true)
    elseif a or b then
      -- (the plan ends there, or starts: the way to it)
      d, unpriced = planSecs(a and a.st or s, b and b.st or s, false)
      if d == nil and unpriced and mayAsk() then d, unpriced = planSecs(a and a.st or s, b and b.st or s, true) end
    end
    if unpriced then whole = false end
    if d and d < best then best = d end
  end
  -- another pass of the way from `from` on where it would be offered: the walks first (cheap), then the soonest far trips
  local reach = passReach(list, s)
  if reach then
    local C = Next.DEFER_CELL
    -- (the walks are indexed every half cell: one passing within reach of p has a point in these cells)
    local r = math.floor((reach + C / 4) / C) + 1
    local cx, cy = math.floor(p[1] / C), math.floor(p[2] / C)
    local seen, far = {}, {}
    for dx = -r, r do
      for dy = -r, r do
        for _, k in ipairs(W.grid[cellKey(cx + dx, cy + dy, p[3])] or {}) do
          if not seen[k] and k >= first then
            seen[k] = true
            local g = W.gaps[k]
            if g.a.st ~= s and g.b.st ~= s then
              local d, near, unpriced = gapDetour(W, k, g, p, false)
              if d and near <= reach then if d < best then best = d end elseif unpriced then far[#far + 1] = k end
            end
          end
        end
      end
    end
    if best > Next.DEFER_ENOUGH and #far > 0 then
      table.sort(far)
      for q = 1, math.min(Next.DEFER_FAR, #far) do
        local d, near, unpriced = gapDetour(W, far[q], W.gaps[far[q]], p, true)
        if unpriced then whole = false elseif d and near <= reach and d < best then best = d end
      end
    end
  end
  -- (a price still missing a trip: taken as "the plan comes by" until the next solve prices it, and not remembered)
  local v = best < huge and (serviceOf(s) + Next.CARRY + best) or huge
  if not whole then v = serviceOf(s) + Next.CARRY
  else deferMemo[s] = { key = key, W = W, ver = W.ver, v = v } end
  return v
end

-- the work still between you and a quest's XP, in seconds: its unfinished objective steps (the planner's s.work) and
-- the plan's walks for them, to each and on to the hand-in (s.walk, yards; the walk on only when the work before it
-- is known). Next.BEHIND_WORK per objective when a step has no s.work or the quest has no objective step. except: an
-- objective that is the stop itself (the solve charges its work as the stop's own time).
local objWork = setmetatable({}, { __mode = "k" })
local function workOf(list, q, except)
  local c = objWork[list]
  if not c or c.gen ~= (list._gen or 0) then
    c = { gen = list._gen or 0, by = {}, back = {}, turn = {} }
    for _, t in ipairs(list) do
      if t.k == "obj" and t.q then
        local e = c.by[t.q]; if not e then e = {}; c.by[t.q] = e end
        local known = tonumber(t.work) ~= nil
        e[#e + 1] = { st = t, secs = tonumber(t.work) or Next.BEHIND_WORK, yd = known and tonumber(t.walk) or 0, known = known }
      elseif t.k == "turnin" and t.q then
        if tonumber(t.walk) and not c.back[t.q] then c.back[t.q] = tonumber(t.walk) end
        if not c.turn[t.q] then c.turn[t.q] = t end
      end
    end
    objWork[list] = c
  end
  local objs = c.by[q]
  if not objs then return Next.BEHIND_WORK end
  local E, St = ns.Engine, ns.State
  if St and St.QuestReady and St.QuestReady(q) then return 0 end -- (all done: the way to the hand-in is the solve's)
  local secs, yards, known = 0, 0, false
  for _, o in ipairs(objs) do
    local ob = o.st ~= except and E.ObjectiveFor and E.ObjectiveFor(o.st)
    if o.st ~= except and not (ob and ob.finished) then
      secs = secs + o.secs; yards = yards + o.yd; known = known or o.known
    end
  end
  if known then yards = yards + (c.back[q] or 0) end
  return secs + yards * OFFNET / speedNow()
end

-- A hub: a place the plan stops at a lot (a town) - Next.HUB_STEPS steps within Next.HUB_YD of it. Hand-ins there are
-- welcome any time; out in the field one is only taken early when its chain goes on right there. The rest wait for the
-- plan's visit to the hub (handing in a pile at once is intended, not chipped away).
Next.HUB_YD, Next.HUB_STEPS, Next.CHAIN_YD = 70, 4, 150
-- A later visit to where you are now (Next.VisitHere): the plan leaves, and comes back here for more - hand-ins, a
-- chain's next part, a trainer. When all of that visit can be done now, doing it now saves the whole trip back.
Next.VISIT_SCAN = 250   -- steps ahead looked through for a later visit here
Next.TRIP_MIN = 120     -- a trip back is never valued at less than this (a hearth back costs its hour of cooldown)
-- -> { now = { step indices you can do this moment }, saves = seconds } or nil
function Next.VisitHere(list, planned, from, pm, px, py, pinst)
  if not pm then return nil end
  local E, St = ns.Engine, ns.State
  local Lv = (UnitLevel and UnitLevel("player")) or 1
  local function preMet(q, handed)
    if not St.PrereqsMet(q, handed) then return false end
    for _, x in ipairs(E.PrereqsOf and E.PrereqsOf(q) or {}) do if not (St.IsCompleted(x) or handed[x]) then return false end end
    return true
  end
  -- quests that have work somewhere ahead (an objective step): their hand-in can't follow a pick-up made now
  local work = {}
  for j = from, math.min(#list, from + Next.VISIT_SCAN) do local s = list[j]; if s.k == "obj" and s.q then work[s.q] = true end end
  -- the visits: runs of steps between trips (or map changes); the first one on your map, past the window
  -- (only once the plan has left here - a trip, or steps somewhere else: until then it is still this visit)
  local left = false
  for x = planned, from - 1 do local t = list[x]; if E.Status(x) ~= "done" and (isTrip(t) or (t.m and t.m ~= pm)) then left = true; break end end
  -- (a hearth or another bind of the plan's before the visit: a bind in it can't come now - the plan's hearths before it
  -- go to the inn the plan bound you at, and a bind between overwrites it)
  local hearthBefore = false
  for x = planned, from - 1 do local k = list[x].k; if k == "hearth" or k == "bind" then hearthBefore = true; break end end
  local j, last = from, math.min(#list, from + Next.VISIT_SCAN)
  local prevPos -- the last place the plan is at before the visit (for the trip's length)
  while j <= last do
    ns.MaybeYield() -- (in the background solve: a slice a frame)
    local s = list[j]
    if isTrip(s) or not s.m or s.m ~= pm or not left then
      if E.Status(j) ~= "done" and (isTrip(s) or (s.m and s.m ~= pm)) then left = true end
      if s.k == "hearth" or s.k == "bind" then hearthBefore = true end
      if s.m and not isTrip(s) and E.Status(j) ~= "done" then prevPos = s end
      j = j + 1
    else
      -- a run on your map: j .. k
      local k = j
      while k + 1 <= last and not isTrip(list[k + 1]) and (not list[k + 1].m or list[k + 1].m == pm) do k = k + 1 end
      local handed, accepted, ok, now, any = {}, {}, true, {}, false
      local load = (St.LogCount and St.LogCount()) or 0
      local cap = (St.MaxLog and St.MaxLog()) or 25
      for x = j, k do
        if x % 8 == 0 then ns.MaybeYield() end
        local t = list[x]
        local stx = E.Status(x)
        if stx ~= "done" then
          any = true
          local can = true
          -- (a step the engine has as "wait" is not doable now, whatever its kind - except a pick-up waiting on a hand-in
          -- (Engine.WaitsForHandIn): preMet below says whether this visit hands that quest in first)
          if (stx == "wait" and not E.WaitsForHandIn(t)) or (t.minLevel and t.minLevel > Lv) or (E.TooHigh and E.TooHigh(t, Lv)) then can = false
          elseif t.k == "obj" or t.k == "grind" or t.unknown then can = false -- work, not a stop: the visit is still needed
          elseif t.k == "bind" and hearthBefore then can = false
          elseif t.k == "accept" then
            can = t.q and preMet(t.q, handed) and load < cap
            if can then accepted[t.q] = true; load = load + 1 end
          elseif t.k == "turnin" then
            can = t.q and (St.QuestReady(t.q) or (accepted[t.q] and not work[t.q]))
            if can then handed[t.q] = true; load = load - 1 end
          end
          if not can then ok = false; break end
          -- doable this moment (not after another step of the visit): a stop the solve can take now
          local nowOk = (t.k ~= "accept" or (E.Available and E.Available(x))) and (t.k ~= "turnin" or St.QuestReady(t.q))
          if nowOk and t.m and t.x then now[#now + 1] = x end
        end
      end
      if ok and any and #now > 0 then
        -- the trip it saves: the plan's way into the visit and out again, against its way past it (planSecs: real trips)
        local first, lastIn, after
        for x = j, k do local t = list[x]; if wpos(t) and E.Status(x) ~= "done" then first = first or t; lastIn = t end end
        for x = k + 1, math.min(#list, k + Next.VISIT_SCAN) do local t = list[x]; if not isTrip(t) and wpos(t) and E.Status(x) ~= "done" then after = t; break end end
        local tin = prevPos and first and planSecs(prevPos, first)
        local saves = tin
        if tin and after and lastIn then
          local tout, past = planSecs(lastIn, after), planSecs(prevPos, after)
          if tout and past then saves = tin + tout - past end
        end
        saves = math.max(Next.TRIP_MIN, saves or Next.TRIP_MIN)
        return { now = now, saves = saves, from = j, to = k }
      end
      if any then return nil end -- the next visit here isn't all doable now: it happens anyway, its stops wait for it
      j = k + 1
    end
  end
  return nil
end
-- (kept per step and list generation, like the memos below)
local hubMemo = setmetatable({}, { __mode = "k" })
-- (the plan's spots by cells of Next.HUB_YD, once per list generation and in the solve's slices: each hand-in looked at
-- walked the whole plan, ~3,500 steps, for its neighbours - a ms or two apiece, none of it able to pause)
local hubIdx = setmetatable({}, { __mode = "k" })
local NOSPOTS = {}
local function hubCells(list)
  local R, gen = Next.HUB_YD, list._gen or 0
  local H = hubIdx[list]
  if H and H.gen == gen and H.R == R then return H end
  local cells = {}
  for j, t in ipairs(list) do
    if j % 128 == 0 then ns.MaybeYield() end
    local tw = wpos(t)
    if tw then
      local key = cellKey(math.floor(tw[1] / R), math.floor(tw[2] / R), tw[3])
      local c = cells[key]
      if not c then c = {}; cells[key] = c end
      c[#c + 1] = tw
    end
  end
  H = { gen = gen, R = R, cells = cells }
  hubIdx[list] = H
  return H
end
function isHub(list, s) -- (declared above: passReach)
  local m = hubMemo[s]
  if m ~= nil and m.list == list and m.gen == (list._gen or 0) then return m.hub end
  local w, n = wpos(s), 0
  if w then
    local H = hubCells(list)
    local R = H.R
    local cx, cy = math.floor(w[1] / R), math.floor(w[2] / R)
    for dx = -1, 1 do
      for dy = -1, 1 do
        for _, tw in ipairs(H.cells[cellKey(cx + dx, cy + dy, w[3])] or NOSPOTS) do
          if (tw[1] - w[1]) ^ 2 + (tw[2] - w[2]) ^ 2 <= R ^ 2 then n = n + 1 end
        end
      end
    end
  end
  hubMemo[s] = { list = list, gen = list._gen or 0, hub = n >= Next.HUB_STEPS }
  return n >= Next.HUB_STEPS
end
Next._isHub = isHub
-- does handing this in open a quest whose pick-up is right there (the chain goes on: hand in, take the next)?
local acceptIdx = setmetatable({}, { __mode = "k" })
function chainsOnHere(list, s) -- (declared above: passReach)
  local deps = s.q and BeelineUnlocks and BeelineUnlocks[s.q]
  local w = wpos(s)
  if not (deps and w) then return false end
  -- (per list generation: a pick-up Stitch.Splice inserts counts)
  local idx = acceptIdx[list]
  if not (idx and idx._gen == (list._gen or 0)) then
    idx = { _gen = list._gen or 0 }
    for _, t in ipairs(list) do if t.k == "accept" and t.q and not idx[t.q] then idx[t.q] = t end end
    acceptIdx[list] = idx
  end
  for _, d in ipairs(deps) do
    local a = idx[d]
    local aw = a and wpos(a)
    if aw and aw[3] == w[3] and (aw[1] - w[1]) ^ 2 + (aw[2] - w[2]) ^ 2 <= Next.CHAIN_YD ^ 2 then return true end
  end
  return false
end

-- is a pick-up the plan passed as behind you a candidate at your level L? Not more than 2 levels above you, nor
-- BEHIND_BELOW or more below (gray quests still pay a little, so the price alone would let them in).
-- Shared with tools/replay.js's "behind you" count.
Next.BEHIND_BELOW = 6
function Next.BehindLevelOk(level, L) return tonumber(level) ~= nil and level <= L + 2 and level > L - Next.BEHIND_BELOW end
-- what a quest you'd take up again is worth, in seconds: its XP at your rate, less the work still to do for it (its
-- objective steps: workOf). The plan never comes back for it (it is behind you), so this is its whole prize
-- (Next.Prize). Shared with tools/replay.js's "leaves work" check, so the check and the pick can't disagree.
-- (Engine.QuestXP applies the game's cut for low quests: 80% at 6 levels below down to 10% at 10+.)
-- the cheapest detour (seconds) of fitting place p into the plan's way from its stop `first` on, among the gaps whose
-- walks pass within reach yards of it - walks, and trips already priced (none asked: a guess never sends you) -> or nil
local function wayFit(W, p, first, reach)
  local C = Next.DEFER_CELL
  local r = math.floor((reach + C / 4) / C) + 1
  local cx, cy = math.floor(p[1] / C), math.floor(p[2] / C)
  local best, seen = nil, {}
  for dx = -r, r do
    for dy = -r, r do
      for _, k in ipairs(W.grid[cellKey(cx + dx, cy + dy, p[3])] or {}) do
        if not seen[k] and k >= first then
          seen[k] = true
          local d, near = gapDetour(W, k, W.gaps[k], p, false)
          if d and near <= reach and (not best or d < best) then best = d end
        end
      end
    end
  end
  return best
end
-- The way to a quest's remaining stops from behind you (seconds): its objectives not finished, then its hand-in, from its
-- pick-up s - the cheaper of a tour out from there and back, or each stop fitted into the plan's way from its step
-- `from` on (wayFit). math.huge: neither (a stop off this continent and off the plan's way). Remembered per solve's
-- prices (priceSig) and list generation.
local travelMemo = setmetatable({}, { __mode = "k" })
Next.BEHIND_RISK = 1.5 -- a quest from behind you must pay this many times its estimated work and way (BehindPrize)
Next.BEHIND_FIT_YD = 500 -- yards: a stop of the quest this close to the plan's way is done on the way
local function behindTravel(list, s, from)
  local p0 = wpos(s)
  if not p0 then return nil end
  local W = way(list)
  local key = from .. ":" .. priceSig()
  local m = travelMemo[s]
  if m and m.key == key and m.W == W and m.ver == W.ver then return m.v end
  local c = objWork[list]
  local E = ns.Engine
  local stops = {}
  for _, o in ipairs((c and c.by[s.q]) or {}) do
    local ob = E.ObjectiveFor and E.ObjectiveFor(o.st)
    if not (ob and ob.finished) and wpos(o.st) and not o.st.unknown then stops[#stops + 1] = wpos(o.st) end
  end
  local t = c and c.turn[s.q]
  if t and wpos(t) then stops[#stops + 1] = wpos(t) end
  local lo, hi = 1, #W.stops + 1
  while lo < hi do local mid = math.floor((lo + hi) / 2); if W.stops[mid].j < from then lo = mid + 1 else hi = mid end end
  local tour, at, fit = 0, p0, 0
  for _, w in ipairs(stops) do
    if tour and w[3] == at[3] then tour = tour + yd(at, w) else tour = nil end
    at = w
    if fit then local d = wayFit(W, w, lo, Next.BEHIND_FIT_YD); fit = d and (fit + d) or nil end
  end
  if tour and at[3] == p0[3] then tour = tour + yd(at, p0) else tour = nil end
  local v = math.min(tour and (tour * OFFNET / speedNow()) or huge, fit or huge)
  travelMemo[s] = { key = key, W = W, ver = W.ver, v = v }
  return v
end
-- is the rest of the quest of stop s - its objectives not finished, its hand-in - in the zone of s itself?
function Next.WorkLocal(list, s)
  if not (s and s.q and s.m) then return false end
  workOf(list, s.q) -- (the quest's objective steps and hand-in, indexed)
  local c = objWork[list]
  local E = ns.Engine
  for _, o in ipairs((c and c.by[s.q]) or {}) do
    local ob = E.ObjectiveFor and E.ObjectiveFor(o.st)
    if not (ob and ob.finished) and o.st.m ~= s.m then return false end
  end
  local t = c and c.turn[s.q]
  return not (t and t.m ~= s.m)
end
function Next.BehindPrize(list, s, L, from)
  local E = ns.Engine
  if not (E.QuestXP and s and s.q and tonumber(s.level)) then return 0 end
  -- (a pick-up the plan's clock prices: the quest's whole bundle there - its stops, work and the way to them, qt - when
  -- that is more than its objectives' work and walks: the plan's bundle is its cost on the plan's way, and a quest
  -- behind you is off it)
  local work = workOf(list, s.q)
  if Next.useClock and s.k == "accept" and tonumber(s.qt) and tonumber(s.qt) > work then work = tonumber(s.qt) end
  -- (and the way to its stops from here, not the plan's walks of long ago: Screecher Spirits, taken up in Tanaris, is
  -- worked in Feralas - priced at its 8 min of planner work and walks, it cost the route 25 min for 17 min of XP)
  if from and s.k == "accept" and Next.rules.behindTravel then
    local tr = behindTravel(list, s, from)
    if tr then
      local secs = 0
      local c = objWork[list]
      for _, o in ipairs((c and c.by[s.q]) or {}) do local ob = E.ObjectiveFor and E.ObjectiveFor(o.st); if not (ob and ob.finished) then secs = secs + o.secs end end
      if secs + tr > work then work = secs + tr end
    end
    -- (and its risk: the work of a quest off the plan's way is the least certain part of a route - an escort that fails, a
    -- drop that won't come, a walk the estimate missed. The pick audit: Get Me
    -- Out of Here!, an escort, 455 s estimated against 666 s of XP, cost the route 23 min)
    work = work * Next.BEHIND_RISK
  end
  return E.QuestXP(s.level, L) / rate() - work
end

-- What doing stop s now is worth, in seconds (see "Now or later" above): the least of what its quest pays and what
-- leaving it costs. from: the plan's step the solve starts at; behind: the plan has passed it for good.
-- What it pays: a hand-in, its XP at your level (a gray one a tenth or so); a pick-up, that less the work of its
-- objectives (Next.BehindPrize); an objective, that less the quest's other objectives. A stop of no quest (a flight
-- path) pays no XP: it is worth the trip back for it, or, when the plan never comes back, the stop and carrying alone.
function Next.Prize(list, s, from, behind)
  -- (one from behind you - a quest you passed, a step below your place for a quest in your log - is left for good at
  -- its own place, but not where the plan's way passes it again and the solve offers it then: a hand-in at a hub the
  -- plan comes back to (DeferCost's behind: its later passes only). Priced as never coming back, three finished
  -- hand-ins at Tarren Mill sent an undead priest across Hillsbrad and back before the plan's own Tarren Mill visit:
  -- 11 min more of the way for 8 min of XP)
  local defer = behind and Next.DeferCost(list, s, from, true) or Next.DeferCost(list, s, from)
  -- (a quest from behind you whose own place is still ahead in the plan - you are ahead of the plan's levels, so it
  -- reads "behind you": the card offers it again as the way passes it, so leaving it costs what DeferCost says, not its
  -- XP. Priced as never coming back, Hemet Nesingwary's pick-up in Thousand Needles came before the plan's hand-in
  -- across the zone: 3.4 min lost on four plans, Premiere Parts in Hyjal 5.2)
  if behind and Next.rules.behindAhead then
    local W = way(list)
    local k = W.at[s]
    if k and W.stops[k].j > from then defer = Next.DeferCost(list, s, from) end
  end
  local E = ns.Engine
  local L = (UnitLevel and UnitLevel("player")) or 1
  local pays
  if s.q then
    if s.k == "accept" then pays = Next.BehindPrize(list, s, L, behind and from or nil)
    else
      local xp = (E.QuestXP and tonumber(s.level)) and E.QuestXP(s.level, L) or tonumber(s.xp) or ((UnitXPMax and UnitXPMax("player") or 10000) * 0.04)
      pays = xp / rate() - (s.k == "obj" and workOf(list, s.q, s) or 0)
    end
  elseif defer == huge then return serviceOf(s) + Next.CARRY
  else return defer end
  return math.min(pays, defer)
end

-- the plan's pick-ups and hand-ins, in order: whole-plan scans use these, not all ~2,500 steps every refresh.
-- Kept per list generation.
local kindsMemo = setmetatable({}, { __mode = "k" })
local function stepsOfKind(list)
  local c = kindsMemo[list]
  if c and c.gen == (list._gen or 0) then return c end
  c = { gen = list._gen or 0, accept = {}, turnin = {} }
  for j, s in ipairs(list) do
    if s.k == "accept" then c.accept[#c.accept + 1] = j elseif s.k == "turnin" then c.turnin[#c.turnin + 1] = j end
  end
  kindsMemo[list] = c
  return c
end
-- the plan's pick-ups with a quest and a level, by where they are: world squares BEHIND_YD on a side, so the scan for
-- pick-ups behind you (gatherExtras) visits the 3 x 3 squares around you - everything within BEHIND_YD - not every
-- pick-up of the plan each solve (~120 of ~950 at level 50). Kept per list generation. also: the card's own pick, which
-- reaches further (BEHIND_KEEP). -> those step numbers, ascending (the order the whole scan had)
local nearMemo = setmetatable({}, { __mode = "k" })
local function acceptsNear(list, px, py, pinst, also)
  local side = Next.BEHIND_YD
  local g = nearMemo[list]
  if not (g and g.gen == (list._gen or 0) and g.side == side) then
    g = { gen = list._gen or 0, side = side, cells = {} }
    for _, j in ipairs(stepsOfKind(list).accept) do
      local s = list[j]
      local w = s.q and tonumber(s.level) and wpos(s)
      if w then
        local key = w[3] .. ":" .. math.floor(w[1] / side) .. ":" .. math.floor(w[2] / side)
        local cell = g.cells[key]; if not cell then cell = {}; g.cells[key] = cell end
        cell[#cell + 1] = j
      end
    end
    nearMemo[list] = g
  end
  local out = {}
  local cx, cy = math.floor(px / side), math.floor(py / side)
  for dx = -1, 1 do
    for dy = -1, 1 do
      local cell = g.cells[pinst .. ":" .. (cx + dx) .. ":" .. (cy + dy)]
      if cell then for k = 1, #cell do out[#out + 1] = cell[k] end end
    end
  end
  local a = also and list[also]
  if a and a.k == "accept" and a.q and tonumber(a.level) then
    local w = wpos(a)
    if w and w[3] == pinst and (math.abs(math.floor(w[1] / side) - cx) > 1 or math.abs(math.floor(w[2] / side) - cy) > 1) then out[#out + 1] = also end
  end
  table.sort(out)
  return out
end
Next._acceptsNear = acceptsNear -- (tests)
-- the first position in idx (ascending step indices) past step j
local function after(idx, j)
  local lo, hi = 1, #idx + 1
  while lo < hi do local mid = math.floor((lo + hi) / 2); if idx[mid] <= j then lo = mid + 1 else hi = mid end end
  return lo
end

local last -- { sig, at, pick, res }
-- the next pick solves afresh, whatever the last one was (/bee report perf times a solve: the dev tools)
function Next.Forget() last = nil; Next.commit = nil end -- (and the work the card is on: Next.commit)
-- "Not now" keeps a quest off the card for a good while: DISMISS_SECS, wherever you ride in the zone - every step of
-- that quest (its pick-up, objectives, hand-in, an added copy), by the quest, not the step (a step with no quest: by
-- its key, Engine.Key). It ends early when the situation is another: you leave the zone (or continent), level up, or
-- the quest moves (progress on it, or it is ready). Kept per character with the clock's time (ns.char.notNow), so a
-- /reload or a relog inside the window keeps it. (It used to end 500 yd from where you said it: half a minute's ride,
-- and the stop was back two minutes later - player report.)
-- the quest's state, as one number: what of its objectives is done, and whether it is ready or in your log
local function progOf(q)
  local Q = q and ns.State.Quest(q)
  if not (Q and Q.on) then return -1 end
  local n = (Q.complete or Q.noObjectives) and 1000000 or 0
  for _, o in ipairs(Q.objectives or {}) do n = n + (tonumber(o.have) or 0) + (o.finished and 1000 or 0) end
  return n
end
local function keyOf(list, j)
  local s = list and list[j]
  if not s then return nil end
  if s.q and s.q > 0 then return "q:" .. s.q end
  return ns.Engine and ns.Engine.Key and ns.Engine.Key(j) or nil
end
Next.DismissKey = keyOf
-- (the clock's time survives a relog; the game's GetTime is what the session's own clock says - either one past the
-- window ends it, and a GetTime that went back - another boot - is not counted)
local function clock() return (time and time()) or 0 end
local function gclock() return (GetTime and GetTime()) or 0 end
-- the "not now" of key, while it holds (m, inst: the zone and continent you are in) -> true; an ended one is dropped
local function holds(key, m, pinst)
  local d = Next.dismissed[key]
  if not d then return false end
  local q = tonumber(key:match("^q:(%d+)$"))
  local lvl = (UnitLevel and UnitLevel("player")) or 0
  local g = gclock()
  if clock() - (d.t or 0) > Next.DISMISS_SECS or (d.g and g >= d.g and g - d.g > Next.DISMISS_SECS) or d.inst ~= pinst or (m ~= nil and d.m ~= m) or d.lvl ~= lvl or (q and d.prog ~= progOf(q)) then
    Next.dismissed[key] = nil; return false
  end
  return true
end
local function hereMap() local ok, m = pcall(ns.State.Position); return ok and m or nil end
local function isDismissed(j, px, py, pinst)
  if next(Next.dismissed) == nil then return false end
  local key = keyOf(BeelineData and BeelineData.steps, j)
  return key ~= nil and holds(key, hereMap(), pinst)
end
Next.IsDismissed = isDismissed
-- is quest q put off ("not now") where you are now? (Engine.Compute: the plan's own step of a no-progress quest)
function Next.QuestOff(q)
  if next(Next.dismissed) == nil or not Next.dismissed["q:" .. q] then return false end
  local ep = ns.Engine and ns.Engine.pos
  local pinst = ep and ep[3]
  if not pinst then local _, _, i = HBD:GetPlayerWorldPosition(); pinst = i end
  return holds("q:" .. q, hereMap(), pinst)
end
-- the "not now"s kept from the last session (FR_LOADED): the same table is saved
function Next.LoadDismissed()
  local t = ns.char and ns.char.notNow
  Next.dismissed = type(t) == "table" and t or {}
  if ns.char then ns.char.notNow = Next.dismissed end
end
ns.On("FR_LOADED", function() pcall(Next.LoadDismissed) end)

----------------------------------------------------------------------------------------------------------------
-- Commitment: the work on the card is the work you're on. Once the card shows a piece of work - its step and the work at
-- that spot: for an objective, the objectives done there (Engine.Group); for an NPC, that quest's other stops at that
-- NPC (Next.PASS_NEAR) - the card stays
-- on that work until it is done or can't be done (not offered, blocked, "not now", not doing), you clearly leave it,
-- or another pick saves a lot. The solve still orders the work inside it as it likes (the nearest objective next):
-- the headline stays on the same quest and place. Without it each threshold the player crossed while doing what the
-- card said (a block's reach, a hold's radius, an extra's bound) turned the card to other work, and back (3.4.0
-- reports: the Tainted Foothills' work and the summit's flight path in Mount Hyjal; a prize near the flight master and
-- the trip out, Winterspring). Two stages:
--   heading there: from when the card shows it. Another pick must save Next.COMMIT_SAVE_HEADING; you leave it when
--     you are COMMIT_LEAVE further from it (by the walk, Travel.WalkYd) than the nearest you came, for
--     COMMIT_LEAVE_SECS;
--   at it (engaged): within its spread + COMMIT_ENGAGE, or your kills count for it. Another pick must save
--     Next.COMMIT_SAVE, nothing is an interrupt (a hand-in at an NPC you pass: the ready-nearby line offers it), and
--     you leave it COMMIT_LEAVE past its spread, for COMMIT_LEAVE_SECS.
-- Letting go for a saving says so on the card (Next.commitLeft: "Saves ~N min - <it> waits"). A trip on the card (fly,
-- hearth, boat) is a unit of its own; a step with no place is none. The block a step came from (Next.VisitNear,
-- Next.LocalBlock) is not held past its own bounds: held, a block's far stops kept the simulated players from the plan's
-- way (thin trips +7%, riding +2%) - only the step on the card is.
-- Cost: a walk over the unit's few steps a solve, and one more solve only when a pick would leave the unit.
----------------------------------------------------------------------------------------------------------------
Next.COMMIT_AREA = 400        -- yards: the furthest a step of the unit may be from the card's step
Next.COMMIT_ENGAGE = 100      -- yards past the unit's spread: you are at it
Next.COMMIT_LEAVE = 400       -- yards (walk) past the unit's spread (at it) or past the nearest you came (heading there)
Next.COMMIT_LEAVE_SECS = 30   -- ...for this long: clearly left, not a swing round a mob
Next.COMMIT_JUMP = 150        -- yards more than a ride could take you since the last look: a jump (hearth, flight, portal) - left at once
Next.COMMIT_SAVE = 240        -- seconds: what another pick must save over finishing the work you're at
Next.COMMIT_SAVE_HEADING = 120 -- ...over the work you're heading to
Next.COMMIT_START = 60        -- yards nearer than where the card showed it: you're heading there (started on it)
Next.COMMIT_READY_NEAR = 400  -- yards (walk): a quest of yours finished with its hand-in this near frees the card (the work further), as done
Next.COMMIT_READY_MARGIN = 300 -- ...or one this much nearer than the work held
Next.COMMIT_FAR = 500         -- yards: further than this from the work, heading there...
Next.COMMIT_WANDER = 300      -- ...yards you move about without coming COMMIT_PROGRESS nearer (for COMMIT_LEAVE_SECS): left it
Next.COMMIT_PROGRESS = 100
Next.commit = nil -- { lead, set = { [step] = true }, steps, w, m, spread, engaged, best, awayAt, live, d }
Next.commitLeft = nil -- { at = the step shown instead, from = the unit's step, saves, t }
Next.leftWork = nil -- { set, w, spread, t }: the work you clearly left - sending you back to it takes a saving
Next.LEFT_SECS = 600
-- (and sending you back to it takes what pulling you off work you are at does, Next.COMMIT_SAVE - not the bar for work
-- you are only heading to: with that one the card went back and forth at it, left far work for other work you rode
-- about by, then back to it at once for exactly that saving - Spear of the Skylord and Area Denial Skunks in Mount
-- Hyjal, t34-hyjal-handins wander on the QuestieDB 1.1.13 plans. You walked away: that says as much as standing at it)
Next.LEFT_SAVE = 240
-- (work left before it, still not come back to, stays left too - leftWork.prev, at most LEFT_KEEP of them: riding about
-- the owl nests, the card left Spear of the Skylord, then Area Denial Skunks, and went back to the first at once)
Next.LEFT_KEEP = 3
Next.LEFT_TRIES = 3 -- (stops tried as the way instead of the left work: the first that can come first)
-- (a step of a quest of that work is of it too: its objective after its pick-up)
local function inLeft(L, s)
  local q = s and s.q
  while L do
    if L.set[s] then return true end
    if q and q > 0 then for t in pairs(L.set) do if t.q == q then return true end end end
    L = L.prev
  end
  return false
end
Next._inLeft = inLeft -- (tests)

local NPC_KIND = { accept = true, turnin = true, fp = true, train = true, bind = true }
local function commitWhy(text) if ns.Why then ns.Why("next", text) end end
local function nameOfStep(s) return s and tostring(s.name or s.text or s.npc or s.k) or "?" end

-- the time a solve's order takes, without what its prizes are worth (a quest behind you counts its XP as time): what
-- another pick must really save to take the card off the work it holds - XP alone never does (players feel the card
-- changing its mind more than a few hundred XP)
local function realSecs(r)
  local p = 0
  for _, st in ipairs(r.seq or {}) do p = p + (tonumber(st.prize) or 0) end
  return p - (r.score or -math.huge)
end
Next._realSecs = realSecs -- (tests)
-- yards from you to step s as yards of line: the walk over OFFNET where the map's walks say the line is too short
local function walkLine(me, s, px, py, pinst)
  local w = wpos(s)
  if not (w and w[3] == pinst) then return nil end
  local line = math.sqrt((w[1] - px) ^ 2 + (w[2] - py) ^ 2)
  local walk = me and ns.Travel and ns.Travel.WalkYd and s.m == me.m and ns.Travel.WalkYd(me, s)
  return walk and math.max(line, walk / OFFNET) or line
end

-- the card shows step i (FR_STEP): inside the unit it stays; other work starts a new one
function Next.CommitShown(i)
  if not Next.rules.commit then Next.commit, Next.leftWork = nil, nil; return end
  local E = ns.Engine
  local list = BeelineData and BeelineData.steps
  local s = i and list and list[i]
  local L = Next.commitLeft
  if L and L.at ~= s then Next.commitLeft = nil end
  local C = Next.commit
  if C and s and C.set[s] then C.lead = s; return end
  -- (a trip on the card - Fly to Eastern Plaguelands - is the work too: what is worth doing before it was weighed when
  -- the card first showed it; on the way to the flight master, only a stop you are standing at comes first)
  -- (where you stood when it showed: you have started on the trip once you moved off from there, Next.TripStarted)
  if s and isTrip(s) then
    local ep = E and E.pos
    local p0
    if ep and gclock() - (ep[4] or 0) < 3 then p0 = { ep[1], ep[2], ep[3] } else local x, y, i2 = HBD:GetPlayerWorldPosition(); if x then p0 = { x, y, i2 } end end
    Next.commit = { lead = s, set = { [s] = true }, steps = { s }, trip = s, live = {}, p0 = p0 }
    return
  end
  local w = s and not s.unknown and Next.KIND[s.k] and s.m and wpos(s)
  if not w then Next.commit = nil; return end
  -- (its spread: how far its places reach from the card's step, a kill area's radius with them)
  local function rOf(t) return t.k == "obj" and tonumber(t.r) or 0 end
  local set, n, spread = { [s] = true }, { s }, rOf(s)
  local A2 = Next.COMMIT_AREA ^ 2
  local function take(t)
    if set[t] then return end
    local tw = wpos(t)
    if not (tw and tw[3] == w[3]) then return end
    local d2 = (tw[1] - w[1]) ^ 2 + (tw[2] - w[2]) ^ 2
    if d2 > A2 then return end
    set[t] = true; n[#n + 1] = t
    local reach = math.sqrt(d2) + rOf(t)
    if reach > spread then spread = reach end
  end
  -- (the work at that spot only: an objective with the objectives done there (Engine.Group, below); at an NPC, that
  -- quest's other stops there. Not the quest's other work or other quests: held to a quest's objectives across the area,
  -- or to its objective out of town after its pick-up, the simulated players broke the plan's own interleaving of the
  -- quests there and went out and back more (thin trips +6%, riding +2%)
  if NPC_KIND[s.k] then -- (the same NPC: its name when the step has one, else that spot)
    local P2 = Next.PASS_NEAR ^ 2
    for j = math.max(1, i - 8), math.min(#list, i + 8) do
      local t = list[j]
      local tw = NPC_KIND[t.k] and t.m == s.m and not t.unknown and wpos(t)
      if tw and tw[3] == w[3] and t.q == s.q and (s.npc == nil or t.npc == s.npc) and (tw[1] - w[1]) ^ 2 + (tw[2] - w[2]) ^ 2 <= P2 then take(t) end
    end
  end
  if E and E.Group then for _, j in ipairs(E.Group(i)) do take(list[j]) end end
  -- (how far you are now, for the jump test: a hearth or a flight right after this is leaving it)
  local px, py, pinst
  local ep = E and E.pos
  if ep and gclock() - (ep[4] or 0) < 3 then px, py, pinst = ep[1], ep[2], ep[3] else px, py, pinst = HBD:GetPlayerWorldPosition() end
  local pm, pmx, pmy
  if ns.State.Position then pm, pmx, pmy = ns.State.Position() end
  local d0 = px and walkLine(pm and { m = pm, x = pmx, y = pmy, w = { px, py, pinst } } or nil, s, px, py, pinst) or nil
  -- (shown where you stand: you're at it already, and it is the nearest you came)
  -- (the quests ready to hand in now: one finished later, by its hand-in, frees the card - commitLive)
  local ready = {}
  local St = ns.State
  local logSet = St.LogSet and St.LogSet()
  if logSet then for q in pairs(logSet) do if St.QuestReady(q) then ready[q] = true end end end
  for _, t in ipairs(n) do if t.q then ready[t.q] = true end end -- (the work's own quest: its hand-in is that work)
  Next.commit = { lead = s, set = set, steps = n, w = w, m = s.m, spread = spread, engaged = d0 ~= nil and d0 <= spread + Next.COMMIT_ENGAGE,
    live = {}, best = d0, d0 = d0, lastD = d0, lastT = d0 and gclock(), ready = ready, moved = 0 }
end
ns.On("FR_STEP", function() local E = ns.Engine; if E and E.CardAt then pcall(Next.CommitShown, E.CardAt()) end end)
-- the trip the card shows (Next.commit.trip): started on once you are Next.COMMIT_START yards off from where it first
-- showed (or on another continent: a hearth, a flight), and from then on for good
function Next.TripStarted(C, px, py, pinst)
  if not (C and C.trip) then return false end
  if C.started then return true end
  local p0 = C.p0
  if not (p0 and px) or p0[3] ~= pinst or (px - p0[1]) ^ 2 + (py - p0[2]) ^ 2 > Next.COMMIT_START ^ 2 then C.started = true end
  return C.started or false
end
local function forgetCommit() Next.commit, Next.commitLeft, Next.leftWork = nil, nil, nil end
ns.On("FR_ROUTE_CHANGED", forgetCommit)
-- (a new session - a /reload, a login - starts without the solve's last pick and the quest it took from behind you
-- too: what of them carries over comes from your saved variables, Next.SaveHeld / Next.RestoreHeld)
ns.OnFreshSession(function() forgetCommit(); Next.Forget(); Next.taken = nil end)

-- What the card holds survives a /reload (and a relog soon after): the same game state gives the same card. The work it
-- committed to (Next.commit: its steps, heading there or at it, the nearest you came), the solve's last pick (its
-- margin, Next.MARGIN), the quest it took from behind you (Next.taken) and the work you clearly left (Next.leftWork)
-- were memory only, and a /reload re-solved from scratch: the card jumped to whatever a fresh solve liked, on 7 of 24
-- mid-walk reloads along a night elf druid's Darkshore and Ashenvale (tools/offplan-lane.js --reload). Kept by step key
-- (Engine.Key: the stops added again at login get the same keys), per character, with the clock's time; taken back by
-- the first solve that finds the steps (pick), at most Next.HELD_SECS later and at the same level, on the same route.
Next.HELD_SECS = 900
Next.HELD_WAIT = 15 -- seconds of the session's clock the first solves wait for the steps (the login's added stops come at +3 s)
local held -- (the saved one, until a solve takes it back)
function Next.SaveHeld()
  local E, list = ns.Engine, BeelineData and BeelineData.steps
  if not (ns.char and E and E._planIndex and list) then return end
  local idx = E._planIndex().idx
  local function k(s) local j = s and idx[s]; return j and E.Key(j) or nil end
  local h = { r = BeelineData.id, t = clock(), lvl = UnitLevel and UnitLevel("player") or 0 }
  local C = Next.commit
  if C and not C.trip then
    local keys = {}
    for _, s in ipairs(C.steps) do keys[#keys + 1] = k(s) end
    if k(C.lead) then h.c = { lead = k(C.lead), keys = keys, engaged = C.engaged or nil, started = C.started or nil, best = C.best, d0 = C.d0 } end
  end
  if last and last.pickStep then h.pick, h.saves, h.ready = k(last.pickStep), last.saves, last.ready end
  if Next.taken then h.taken = k(Next.taken) end
  local function saveLeft(LW)
    if not LW then return nil end
    local keys = {}
    for s in pairs(LW.set) do keys[#keys + 1] = k(s) end
    return { keys = keys, w = LW.w, spread = LW.spread, ago = gclock() - LW.t, prev = saveLeft(LW.prev) }
  end
  h.left = saveLeft(Next.leftWork)
  ns.char.held = (h.c or h.pick or h.taken or h.left) and h or nil
end
ns.On("PLAYER_LOGOUT", function() pcall(Next.SaveHeld) end)
function Next.LoadHeld()
  local h = ns.char and ns.char.held
  if ns.char then ns.char.held = nil end
  held = nil
  if type(h) == "table" and clock() - (tonumber(h.t) or 0) <= Next.HELD_SECS and h.lvl == (UnitLevel and UnitLevel("player") or 0) then
    held = h; held.until_ = gclock() + Next.HELD_WAIT
  end
end
ns.On("FR_LOADED", function() pcall(Next.LoadHeld) end)
-- (the first solves after a login: the held card back, once its steps are there) -> nothing
local function restoreHeld(list)
  local h = held
  if not h then return end
  local E = ns.Engine
  if gclock() > h.until_ or not (BeelineData and BeelineData.id == h.r) then held = nil; return end
  local byKey = {}
  for j = 1, #list do local key = E.Key(j); if key then byKey[key] = j end end
  local function need(key) return key == nil or byKey[key] ~= nil end
  if not (need(h.pick) and need(h.taken) and need(h.c and h.c.lead)) then return end -- (not all there yet: the login's added stops)
  held = nil
  if h.c then
    local j = byKey[h.c.lead]
    if E.Status(j) == "todo" or E.Status(j) == "notready" then
      Next.CommitShown(j)
      local C = Next.commit
      if C and C.lead == list[j] then
        for _, key in ipairs(h.c.keys or {}) do local t = byKey[key] and list[byKey[key]]; if t and not C.set[t] then C.set[t] = true; C.steps[#C.steps + 1] = t end end
        C.engaged, C.started = h.c.engaged or C.engaged, h.c.started or C.started
        if tonumber(h.c.best) and (not C.best or h.c.best < C.best) then C.best = h.c.best end
        if tonumber(h.c.d0) then C.d0 = h.c.d0 end
      end
    end
  end
  if h.pick and byKey[h.pick] then local j = byKey[h.pick]; last = { sig = nil, at = -math.huge, pick = j, pickStep = list[j], saves = h.saves, ready = h.ready } end -- (ready: the hand-in rule put it there, Next.ReadyFirst)
  if h.taken and byKey[h.taken] then Next.taken = list[byKey[h.taken]] end
  local function loadLeft(e, depth)
    if type(e) ~= "table" or depth > Next.LEFT_KEEP then return nil end
    local set = {}
    for _, key in ipairs(e.keys or {}) do local t = byKey[key] and list[byKey[key]]; if t then set[t] = true end end
    local prev = loadLeft(e.prev, depth + 1)
    if not next(set) then return prev end
    return { set = set, w = e.w, spread = e.spread or 0, t = gclock() - (tonumber(e.ago) or 0), prev = prev, list = list }
  end
  if h.left then Next.leftWork = loadLeft(h.left, 1) end
  commitWhy("the card as it was before the reload: " .. tostring(h.pick or (h.c and h.c.lead) or "-"))
end
Next._restoreHeld = restoreHeld -- (tests)

-- a quest in your log finished since the card took on its work (C.ready: those ready then), whose hand-in on the route
-- is near you (COMMIT_READY_NEAR) or clearly nearer than the work (COMMIT_READY_MARGIN) -> that hand-in's step, or nil.
-- Such a hand-in frees the card as the work done would: a gnome warlock in Mount Hyjal finished Feathers in Flight and
-- Final Death 730 yd from their hand-ins, and the card stayed on Cleansing Winds' pick-up across the zone ("on the way")
-- while the same spot after a login showed the Feathers hand-in. One that is still far is looked at again each solve
-- (C.soon) as you move. The log is read only when it changed (State.logGen), the route's hand-ins only for a quest just
-- finished
local function readyFrees(C, c, me, d)
  local St, E, list = ns.State, c.E, c.list
  local gen = St.logGen or 0
  if C.logGen ~= gen then
    C.logGen = gen
    local logSet = St.LogSet and St.LogSet()
    if logSet then
      for q in pairs(logSet) do
        if not C.ready[q] and St.QuestReady(q) then
          C.ready[q] = true
          local turnins = stepsOfKind(list).turnin
          for x = 1, #turnins do
            local j = turnins[x]
            if list[j].q == q and E.Status(j) == "todo" then C.soon = C.soon or {}; C.soon[#C.soon + 1] = list[j] end
          end
        end
      end
    end
  end
  local soon = C.soon
  if not soon then return nil end
  local idx = E._planIndex and E._planIndex().idx
  for k = #soon, 1, -1 do
    local s = soon[k]
    local j = idx and idx[s]
    if not j or E.Status(j) ~= "todo" then table.remove(soon, k)
    else
      local dh = walkLine(me, s, c.px, c.py, c.pinst)
      if dh and ((dh <= Next.COMMIT_READY_NEAR and d > Next.COMMIT_READY_NEAR) or dh <= d - Next.COMMIT_READY_MARGIN) then return s, dh end
    end
  end
  if #soon == 0 then C.soon = nil end
  return nil
end

-- the unit as it stands for this solve: its steps still to do (C.live), how far you are, at it or not, left it or
-- not -> the commitment, or nil (done, impossible, or left: let go)
local function commitLive(c)
  if not Next.rules.commit then return nil end
  local C = Next.commit
  if not C then return nil end
  -- (a trip: held while the card shows it; it counts only while it is the plan's step - choosePick)
  if C.trip then
    return C
  end
  local E, list, px, py, pinst = c.E, c.list, c.px, c.py, c.pinst
  local idx = E._planIndex and E._planIndex().idx
  if not (idx and (idx[C.lead] or idx[C.steps[1]])) then Next.commit = nil; return nil end -- (another route)
  local me = c.here[1] and { m = c.here[1], x = c.here[2], y = c.here[3], w = { px, py, pinst } } or nil
  local live = C.live
  for k = #live, 1, -1 do live[k] = nil end
  local near, nd2 = nil, nil
  for _, t in ipairs(C.steps) do
    local j = idx[t]
    if j then
      local st = E.Status(j)
      if (st == "todo" or st == "notready") and not (t.q and t.q > 0 and ns.Nope and ns.Nope(t.q)) and not isDismissed(j, px, py, pinst) then
        live[#live + 1] = j
        local w = wpos(t)
        local d2 = w and w[3] == pinst and (w[1] - px) ^ 2 + (w[2] - py) ^ 2
        if d2 and (not nd2 or d2 < nd2) then near, nd2 = j, d2 end
      end
    end
  end
  if #live == 0 then Next.commit = nil; return nil end -- (done or impossible: the card moves on)
  local d = near and walkLine(me, list[near], px, py, pinst) or math.huge
  C.d = d
  if C.ready then
    local hs, dh = readyFrees(C, c, me, d)
    if hs then
      commitWhy("let go of " .. nameOfStep(C.lead) .. ": " .. nameOfStep(hs) .. " is ready to hand in, " .. math.floor(dh) .. " yd off")
      Next.commit = nil
      if last and last.pickStep and C.set[last.pickStep] then last = nil end -- (as done: no margin for the work let go)
      return nil
    end
  end
  if not C.engaged then
    local at = d <= C.spread + Next.COMMIT_ENGAGE
    if not at and E.RecentProgress then for _, j in ipairs(live) do if E.RecentProgress(j) then at = true; break end end end
    if at then C.engaged, C.awayAt = true, nil end
  end
  if not C.best or d < C.best then C.best = d end
  -- (started on it: at it, or COMMIT_START nearer than where the card showed it - until then the card's step is only
  -- what it shows, and the solve's own margin holds it: a far step shown in town did not keep the town's own stops
  -- from coming first, and the simulated player went out for one thing and back - thin trips 92 -> 154)
  if not C.started and (C.engaged or (C.d0 and C.best <= C.d0 - Next.COMMIT_START)) then C.started = true end
  local limit = C.engaged and (C.spread + Next.COMMIT_LEAVE) or (C.best + Next.COMMIT_LEAVE)
  local now = gclock()
  -- (further than a ride since the last look could take you - a hearth, a flight, a portal, a summon: you went, at once)
  local jumped = C.lastD and d - C.lastD > speedNow() * 1.5 * math.max(1, now - (C.lastT or now)) + Next.COMMIT_JUMP
  C.lastD, C.lastT = d, now
  -- (far from it and not coming nearer while you move about - other work, never toward it: left it too, though you
  -- never went COMMIT_LEAVE past the nearest you came. Standing still is not leaving)
  local lp = C.lastP
  if lp and lp[3] == pinst then C.moved = (C.moved or 0) + math.sqrt((px - lp[1]) ^ 2 + (py - lp[2]) ^ 2) end
  C.lastP = { px, py, pinst }
  -- (progress by the straight line or by the walk: a ride toward it on a winding way nears it by one or the other - a
  -- switchback down a cliff by the walk, a road round a lake by the line)
  local sd = nd2 and math.sqrt(nd2) or math.huge
  if not C.markD or sd <= C.markD - Next.COMMIT_PROGRESS or d <= (C.markW or math.huge) - Next.COMMIT_PROGRESS then C.markD, C.markW, C.markT, C.moved = sd, d, now, 0 end
  local wandered = not C.engaged and d > Next.COMMIT_FAR and (C.moved or 0) >= Next.COMMIT_WANDER and now - C.markT >= Next.COMMIT_LEAVE_SECS
  if d > limit or wandered then
    C.awayAt = C.awayAt or now
    if jumped or wandered or now - C.awayAt >= Next.COMMIT_LEAVE_SECS then
      commitWhy("left the work at " .. nameOfStep(C.lead) .. ": you went " .. (d == math.huge and "elsewhere" or (math.floor(d) .. " yd off")) .. ((wandered and d <= limit) and ", no nearer as you moved about" or ""))
      Next.commit = nil
      -- (and the solve's memory of it: the margin would keep the card on the very work you left; sending you back to
      -- it takes a real saving, Next.leftWork, until you come back near it or LEFT_SECS pass)
      if last and last.pickStep and C.set[last.pickStep] then last = nil end
      Next.leftWork = { set = C.set, w = C.w, spread = C.spread, t = now, prev = Next.leftWork, list = BeelineData and BeelineData.steps }
      local L, n = Next.leftWork, 1
      while L.prev do n = n + 1; if n > Next.LEFT_KEEP then L.prev = nil else L = L.prev end end
      return nil
    end
  else
    C.awayAt = nil
  end
  return C
end
Next._commitLive = commitLive -- (tests)

-- the unit's stop for this solve (c.cst): its step to do nearest you among the stops, or added as one when the window
-- left it out (a bound it crossed: it stays a candidate while you're on it)
local function commitStops(c)
  local C = c.C
  if not C then return end
  local E, list, byStep, pinst, px, py = c.E, c.list, c.byStep, c.pinst, c.px, c.py
  local best, bd2, add, ad2
  for _, j in ipairs(C.live) do
    local s = list[j]
    local w = wpos(s)
    local d2 = w and w[3] == pinst and (w[1] - px) ^ 2 + (w[2] - py) ^ 2 or math.huge
    if byStep[j] then
      if not bd2 or d2 < bd2 then best, bd2 = j, d2 end
    elseif E.Status(j) == "todo" and w and (s.k ~= "accept" or (c.roomInLog and (not E.Available or E.Available(j)) and not Next.GiverOff(s))) then
      if not ad2 or d2 < ad2 then add, ad2 = j, d2 end
    end
  end
  if not best and add and (C.started or C.engaged) then -- (only for work you started on: what the card merely shows is the solve's)
    local s = list[add]
    local behind = (E.BehindYou and E.BehindYou(s)) or nil
    local prize = Next.Prize(list, s, c.planned, behind)
    if c.add(add, { prize = math.max(0, tonumber(prize) or 0), opt = true, commit = true, behind = behind }) then best = add end
  end
  c.cst = best
end
-- -> the step index to show, or nil (the plan's own next step stands)
-- Already where the plan goes after its next trip (you flew on ahead, or rode somewhere yourself): the plan's steps
-- in the zone you're in come first, the trip and what it was for wait (the card comes back to them after).
-- Only past an errand: what the plan does elsewhere before it comes here is at most Next.REJOIN_ERRAND seconds of
-- work. Past a whole zone it is the plan's later visit, not its next (taking it early causes zone ping-pong).
-- -> the first step of the plan to do on your map past the trip (within Next.REJOIN_SCAN steps), for the plan's clock to
-- price (Next.RejoinLoses: here first against the plan's way); and, for a plan without a clock, the first of
-- Next.REJOIN_MIN or more of them in a row past at most Next.REJOIN_ERRAND seconds of its work elsewhere (or nil)
Next.REJOIN_SCAN, Next.REJOIN_MIN, Next.REJOIN_ERRAND, Next.REJOIN_LOOK = 250, 4, 600, 1800
function Next.LocalBlock(list, planned, pm)
  local trip = list[planned]
  if not (pm and trip and trip.to and trip.to ~= pm) then return nil end
  local E = ns.Engine
  local j0, n, away = nil, 0, 0
  local first -- (the first step to do here past the trip: what the plan's clock prices, Next.RejoinLoses)
  for j = planned + 1, math.min(#list, planned + Next.REJOIN_SCAN) do
    local s = list[j]
    if Next.KIND[s.k] and s.m then
      local st = E.Status(j)
      if s.m == pm then
        if st == "todo" then
          first = first or j
          j0 = j0 or j; n = n + 1
          if n >= Next.REJOIN_MIN and away <= Next.REJOIN_ERRAND then return first, j0 end
        end
      elseif st ~= "done" then
        -- (past the first block here, with the plan's clock to price it, the rest is not looked at: the bounds below are
        -- only for a plan without one - perf, a step's status each)
        if first and tonumber(list[first].dt) then return first, nil end
        if st == "todo" and j0 then j0, n = nil, 0 end -- (a few steps here, then away again: not worth leaving the plan for)
        -- (the plan's own work elsewhere first - waiting ones too, the plan does them on that visit; a stop the route only
        -- took in is a prize, not the plan's way)
        if not s.inserted then away = away + ((s.k == "obj" and tonumber(s.work)) or Next.SERVICE[s.k] or 15) end
        -- (a candidate bound, not the decision: this much of the plan's work elsewhere first and it comes back here as a
        -- later visit - the clock would price it a loss anyway)
        if not first and away > Next.REJOIN_LOOK then return nil end
      end
    end
  end
  return first, nil
end

-- (Coming into the plan's zone at another spot than its own has no rule of its own any more - Next.HereBlock started
-- the window at the plan's later steps around you when its next step was far. The solve prices it: off the plan's way
-- (Next.OffWay) its order counts less and less (Horizon.STABLE_FAR / STABLE_GONE), and the travel is the walk.)
-- only away from its towns: with a town's hub (Next.HUB_STEPS steps within Next.HUB_YD, a flight master by it) within
-- VISIT_HUB_YD of you, the town's order - the hub loop - is the plan's to keep, as it was
Next.VISIT_FAR, Next.VISIT_GAP, Next.VISIT_NEAREST, Next.VISIT_HUB_YD, Next.VISIT_NEAR = 400, 300, 5, 300, 300
-- Work near you when the plan's next step is far across the zone: a player who joins or rejoins the plan mid-zone (an
-- update that reorders the zone, a save from another order) has the plan's next step where the zone's pass begins, and
-- was sent there past ready work. With that step over VISIT_FAR_JOIN by the walk and VISIT_DONE_AHEAD or more of the
-- visit's later steps done already (you came from another order of it - not following the plan, whose next step across
-- the zone is its way), and that step no hand-in (a hand-in in town is the hub loop's: Theramore's after The Orc
-- Report, pick audit t02), "next to you" reaches out to
-- VISIT_NEAR_SHARE of that walk (up to VISIT_NEAR_MAX), and a hand-in of a quest you have finished counts as work there
-- (otherwise a hand-in waits for the plan's own visit: the hub loop), and a quest camp by a flight master is no town to
-- keep the order of unless you stand in it (VISIT_HUB_YD of the flight master). Mount Hyjal after 3.12.0's one pass: a gnome
-- warlock at the Bone Pile with Amalgamated Marrow taken was sent 1,130 yd to Ketharas past the slime at their feet; one
-- in the west with two quests finished 640-730 yd from their hand-ins, 1,235 yd to Kaylaena. Then the plan's order goes
-- on from there, from the first step of that camp (VISIT_CAMP_YD).
Next.VISIT_FAR_JOIN, Next.VISIT_NEAR_SHARE, Next.VISIT_NEAR_MAX, Next.VISIT_CAMP_YD, Next.VISIT_DONE_AHEAD = 1000, 0.6, 800, 150, 3
local nearBuf = {}
-- (a town: a flight master of the map within VISIT_HUB_YD of world point w - a quest camp out in the zone is no town:
-- Mount Hyjal's camps east of Bluebell are hubs by their steps, and the hub loop is a town's)
local function townAt(m, w)
  local hub2 = Next.VISIT_HUB_YD ^ 2
  for _, f in ipairs((ns.FLIGHT and ns.FLIGHT[m]) or {}) do
    local fx, fy, fi = HBD:GetWorldCoordinatesFromZone(f[1], f[2], m)
    if fx and fi == w[3] and (fx - w[1]) ^ 2 + (fy - w[2]) ^ 2 <= hub2 then return true end
  end
  return false
end
-- (does handing in quest a open quest b - BeelineUnlocks)
local function opens(a, b)
  local u = a and BeelineUnlocks and BeelineUnlocks[a]
  if not (u and b) then return false end
  for _, q in ipairs(u) do if q == b then return true end end
  return false
end
function Next.VisitNear(list, planned, px, py, pinst, here, planVisit)
  if not (px and here and here[1] and list[planned]) then return nil end
  local E = ns.Engine
  local me = { m = here[1], x = here[2], y = here[3], w = { px, py, pinst } }
  local j1, n, hubNear = nil, 0, false
  local hub2 = Next.VISIT_HUB_YD ^ 2
  for k = 1, Next.VISIT_NEAREST do nearBuf[k] = nil end
  local doneAhead = 0
  for j = planned, math.min(#list, planned + Next.REJOIN_SCAN) do
    local s = list[j]
    if isTrip(s) then break end
    if j > planned and Next.KIND[s.k] and not s.inserted and E.Status(j) == "done" then doneAhead = doneAhead + 1 end
    if planVisit and s.m and not s.unknown then
      -- (the plan's visit is to the zone you are in: its next placed step is here)
      if not j1 and s.m ~= me.m and E.Status(j) == "todo" then return nil end
      if s.m == me.m then
        local w = wpos(s)
        if not hubNear and w and w[3] == pinst and (w[1] - px) ^ 2 + (w[2] - py) ^ 2 <= hub2 and isHub(list, s) and townAt(s.m, w) then hubNear = true end
      end
    end
    -- (on the plan, a hand-in waits for the plan's own visit to its town - the hub loop: work and pick-ups only)
    if Next.KIND[s.k] and s.m == me.m and not s.unknown and E.Status(j) == "todo" and not Next.GiverOff(s) then
      local w = wpos(s)
      local readyIn = planVisit and s.k == "turnin" and j1 and s.q and ns.State.OnQuest(s.q) and ns.State.QuestReady(s.q)
      if w and w[3] == pinst and not (planVisit and s.k == "turnin" and j1 and not readyIn) then
        j1 = j1 or j
        local l2 = (w[1] - px) ^ 2 + (w[2] - py) ^ 2
        -- (the nearest few in a line, kept in order)
        local at = n + 1
        while at > 1 and nearBuf[at - 1].l2 > l2 do at = at - 1 end
        if at <= Next.VISIT_NEAREST then
          for k = math.min(n, Next.VISIT_NEAREST - 1), at, -1 do nearBuf[k + 1] = nearBuf[k] end
          nearBuf[at] = { j = j, l2 = l2, joinOnly = readyIn or nil }
          n = math.min(n + 1, Next.VISIT_NEAREST)
        end
      end
    end
  end
  if not j1 then return nil end
  local walkYd = ns.Travel and ns.Travel.WalkYd
  local function walk(s, l)
    local w = me and walkYd and s.m == me.m and walkYd(me, s)
    return w and math.max(l, w / OFFNET) or l
  end
  local w1 = wpos(list[j1])
  local d1 = walk(list[j1], math.sqrt((w1[1] - px) ^ 2 + (w1[2] - py) ^ 2))
  if d1 < Next.VISIT_FAR then return nil end
  -- (by a town, its order is the plan's - unless the plan's next step is across the zone, VISIT_FAR_JOIN: then the town's
  -- order isn't what the card is keeping)
  -- (joined mid-visit: the plan's own later steps here are done already, VISIT_DONE_AHEAD of them - you came from
  -- another order of the visit; and the plan's step is no hand-in: a hand-in back in town is the hub loop's)
  local far = d1 >= Next.VISIT_FAR_JOIN and doneAhead >= Next.VISIT_DONE_AHEAD and list[j1].k ~= "turnin"
  -- (and not while you follow the plan: its step before that one done right where you stand - you took this camp's
  -- quests in the plan's order, and its next step across the zone is its way. Dustwallow, a gnome warlock who joined at
  -- 37: The Orc Report taken at Jarl's, the plan on to Theramore for the spices, and the card rode 540 yd north for the
  -- pick-up of Stinky's Escape the plan comes back for: pick audit t02)
  if far then
    for k = j1 - 1, math.max(1, j1 - Next.REJOIN_SCAN), -1 do
      local t = list[k]
      if isTrip(t) then break end
      if Next.KIND[t.k] and t.m and not t.inserted and not t.unknown then
        local tw = t.m == me.m and E.Status(k) == "done" and wpos(t)
        if tw and tw[3] == pinst and (tw[1] - px) ^ 2 + (tw[2] - py) ^ 2 <= Next.VISIT_NEAR ^ 2 then far = false end
        break
      end
    end
  end
  if hubNear and not (far and not townAt(me.m, me.w)) then return nil end
  local bj, bd
  for k = 1, n do
    local e = nearBuf[k]
    local d = (not e.joinOnly or far) and walk(list[e.j], math.sqrt(e.l2)) or math.huge
    if not bd or d < bd then bj, bd = e.j, d end
  end
  -- (next to you, Next.VISIT_NEAR: not merely nearer, far from both)
  local nearYd = Next.VISIT_NEAR
  if far then nearYd = math.max(nearYd, math.min(Next.VISIT_NEAR_MAX, d1 * Next.VISIT_NEAR_SHARE)) end
  if bj and bj ~= j1 and bd <= nearYd and bd + Next.VISIT_GAP <= d1 then
    -- (from the first step to do at that spot: a hand-in there before it comes into the window too - its chain's pick-up
    -- right after it, Next.PASS_NEAR)
    -- (across the zone, VISIT_FAR_JOIN: from the first step of that camp, VISIT_CAMP_YD - you join the plan at the camp)
    local bw = wpos(list[bj])
    local campYd = far and Next.VISIT_CAMP_YD or Next.PASS_NEAR
    for j = bj - 1, j1 + 1, -1 do
      local t = list[j]
      local tw = t.m == me.m and not t.unknown and Next.KIND[t.k] and wpos(t)
      if tw and tw[3] == bw[3] and (tw[1] - bw[1]) ^ 2 + (tw[2] - bw[2]) ^ 2 <= campYd ^ 2 and E.Status(j) == "todo"
        and (t.k ~= "turnin" or opens(t.q, list[bj].q)) then bj = j end
    end
    return bj
  end
  return nil
end

-- Does quest q start a chain for this zone: does it open (BeelineUnlocks) a quest with steps on your route in the
-- map or zone given? (a pick-up just over the border whose follow-ups are here may take you out of the zone - Next's
-- leavesZone). The quests per map are indexed once per route, not walked per solve.
local zoneIdx = { list = nil, gen = 0, byQ = nil }
function Next.ChainsInto(q, map, zone)
  local deps = q and BeelineUnlocks and BeelineUnlocks[q]
  if not deps or #deps == 0 or not (map or zone) then return false end
  local list = BeelineData and BeelineData.steps
  if not list then return false end
  if zoneIdx.list ~= list or zoneIdx.gen ~= (list._gen or 0) then
    local byQ = {}
    for _, t in ipairs(list) do
      if t.q and t.q > 0 and (t.m or t.zone) then
        local e = byQ[t.q]; if not e then e = {}; byQ[t.q] = e end
        if t.m then e[t.m] = true end
        if t.zone then e[t.zone] = true end
      end
    end
    zoneIdx.list, zoneIdx.gen, zoneIdx.byQ = list, list._gen or 0, byQ
  end
  for _, d in ipairs(deps) do
    local e = zoneIdx.byQ[d]
    if e and ((map and e[map]) or (zone and e[zone])) and not (ns.State.IsCompleted and ns.State.IsCompleted(d)) then return true end
  end
  return false
end

-- A pick-up of this town (step j) left behind as the card's step i takes you out: does a player feel it? -> needed, why
--   on your way out: its giver within Next.PF_WALK_YD of the straight way from you to step i - you walk past it (as
--   tools/feel.js's walk-past);
--   a return: no later step of this visit (until the plan's next flight, hearth or boat) comes within Next.HERE_YD of
--   it - the plan would send you back here for it.
-- Otherwise it is picked up later, passing back through town: no need to stop now. Shared with replay.js's HEADS-OUT
-- (Moments.HeadsOutKind), so the card's rule and the check agree.
Next.PF_WALK_YD = 40
function Next.FitsAny() return true end -- (Next.PickupFirst's fits when a slot is sure: see choosePick)
function Next.TownPickupNeeded(i, j, planned)
  local E = ns.Engine
  local list = BeelineData and BeelineData.steps
  local s, t = i and list and list[i], j and list and list[j]
  if not (s and t) then return true, "no step" end
  local tw = wpos(t)
  if not tw then return true, "no place for the pick-up" end
  local px, py, pinst = HBD:GetPlayerWorldPosition()
  local sw = not s.unknown and wpos(s)
  if px and sw and sw[3] == pinst and tw[3] == pinst and ns.Travel and ns.Travel.SegDist
    and ns.Travel.SegDist(tw[1], tw[2], { px, py, pinst }, sw) <= Next.PF_WALK_YD then
    return true, "its giver is on your way out"
  end
  -- (a pick-up taken later needs a log slot then: with one left, the plan's next pick-up takes it first - unless the
  -- card's step is a hand-in, which frees a slot on the way: mutate sweep, Redridge at 39/40, Missing In Action)
  local St = ns.State
  if s.k ~= "turnin" and St.LogCount and St.MaxLog and St.LogCount() >= St.MaxLog() - 1 then return true, "one log slot left: it is this pick-up's now" end
  local from = planned or E.planned or i
  for k = from, math.min(#list, from + 60) do
    local u = list[k]
    if isTrip(u) then break end
    if k ~= j and k ~= i and E.Status(k) ~= "done" and not u.unknown then
      local uw = wpos(u)
      if uw and uw[3] == tw[3] and (uw[1] - tw[1]) ^ 2 + (uw[2] - tw[2]) ^ 2 <= Next.HERE_YD ^ 2 then
        return false, "picked up later on the way: no return (the plan is back here for step " .. k .. ")"
      end
    end
  end
  return true, "the plan sends you back here for it"
end

-- The plan's next return to where you stand (Next.ReturnHere): the plan heads out - a trip (a hearth, a flight) or its
-- steps beyond Next.HERE_FAR of you - and comes back here soon, within Next.RETURN_SECS of its own clock (the steps'
-- dt; Next.RETURN_STEPS steps for a plan without it). -> the first and the last step of that return (its run of steps
-- until the next trip or step beyond Next.HERE_FAR), or nil. Its pick-ups within Next.RETURN_YD of you - givers
-- around you, not across town - are what the plan sends you back here for. Zephras Isle (skyborne, level 7): the plan hearthed from Shen'dar Village to the city in the
-- south for Eluvi'ana and Blood Tithe, then walked back for the four pick-ups around the player there.
Next.RETURN_SECS, Next.RETURN_STEPS, Next.RETURN_YD = 1200, 12, 100
function Next.ReturnHere(list, planned, px, py, pinst)
  if not (px and list and planned and list[planned]) then return nil end
  local E = ns.Engine
  local function d2(s) local w = wpos(s); return w and w[3] == pinst and (w[1] - px) ^ 2 + (w[2] - py) ^ 2 or nil end
  local far2, here2 = Next.HERE_FAR ^ 2, Next.HERE_YD ^ 2
  local last = math.min(#list, planned + Next.REJOIN_SCAN)
  local out, secs, clocked, first = false, 0, false, nil
  for j = planned, last do
    local s = list[j]
    if first then
      if isTrip(s) then return first, j - 1 end
      if s.m and not s.unknown then local dd = d2(s); if not dd or dd > far2 then return first, j - 1 end end
    else
      -- (each step's status once: asked for the clock, then for where it is)
      local st = j > planned and E.Status(j) or nil
      if st and st ~= "done" then
        local dt = tonumber(s.dt)
        if dt then clocked = true; secs = secs + dt end
      end
      if (clocked and secs > Next.RETURN_SECS) or (not clocked and j - planned > Next.RETURN_STEPS) then return nil end
      if isTrip(s) then out = true
      elseif s.m and not s.unknown and (st or E.Status(j)) ~= "done" then
        local dd = d2(s)
        if not dd or dd > far2 then out = true
        elseif out and dd <= here2 then first = j end
      end
    end
  end
  if first then return first, last end
  return nil
end

-- Pick-ups before heading out: a quest taken now is worked on the same trip out. When the card's pick takes you away
-- (beyond Next.HERE_YD, or to work with no known spot), the quests the plan picks up in this town before its next trip -
-- offered now, givers within Next.HERE_YD of you - come first, nearest first. -> that pick-up, or nil
-- And the pick-ups of the plan's return here (Next.ReturnHere, rule returnPickup): the plan sends you away and back
-- for them - near beats far, the card never walks you off past quests offered at your feet that the plan comes back for.
-- fits(j) (optional): the pick-up has a log slot - the solve's window holds it, or room is left past the window's own
-- (a giver with no slot is no must-stop).
local function townPickupOk(E, s, j, fits)
  return s.k == "accept" and s.q and E.Status(j) == "todo" and (not E.Available or E.Available(j)) and not (ns.Nope and ns.Nope(s.q))
    and not (E.Outlevelled and E.Outlevelled(s)) and (not fits or fits(j)) and not Next.GiverOff(s)
end
-- the pick-ups of the plan's return here (above) a player feels left -> nearest index, its squared yards; or nil
function Next.ReturnPickup(list, planned, px, py, pinst, fits)
  local r0, r1 = Next.ReturnHere(list, planned, px, py, pinst)
  if not r0 then return nil end
  local E, best, bd = ns.Engine, nil, nil
  for j = r0, r1 do
    local s = list[j]
    if townPickupOk(E, s, j, fits) then
      local w = wpos(s)
      local dd = w and w[3] == pinst and (w[1] - px) ^ 2 + (w[2] - py) ^ 2 or nil
      if dd and dd <= Next.RETURN_YD ^ 2 and (not bd or dd < bd) then best, bd = j, dd end
    end
  end
  return best, bd
end
function Next.PickupFirst(list, planned, pick, px, py, pinst, fits)
  if not (px and list and planned and list[planned]) then return nil end
  local E = ns.Engine
  local function d2(s) local w = wpos(s); return w and w[3] == pinst and (w[1] - px) ^ 2 + (w[2] - py) ^ 2 or nil end
  local p = pick and list[pick]
  local pd = p and d2(p)
  if p and pd and pd <= Next.HERE_YD ^ 2 then return nil end -- (the card's stop is right here: no heading out yet)
  local best, bd
  -- (a pick-up across the zone heads out too - only the return's pick-ups then: this visit's own before it are the
  -- solve's to order, as they were. Blood Tithe's giver 870 yd south, the plan's next step, sent a level 7 skyborne out
  -- of Shen'dar Village past four givers the plan came back for)
  if not (p and p.k == "accept") then
    for j = planned, math.min(#list, planned + Next.REJOIN_SCAN) do
      local s = list[j]
      if isTrip(s) then break end
      -- (this visit only: a step with a known spot beyond Next.HERE_FAR ends it; the plan's return here is below)
      if j > planned and s.m and not s.unknown then local dd = d2(s); if not dd or dd > Next.HERE_FAR ^ 2 then break end end
      if townPickupOk(E, s, j, fits)
        -- (only one you'd walk past or come back for: picked up later passing back through town, it needn't come first -
        -- the pick audit found the town pick-up first lost time, kept for these it finds what a player feels)
        and Next.TownPickupNeeded(pick or planned, j, planned) then
        local dd = d2(s)
        if dd and dd <= Next.HERE_YD ^ 2 and (not bd or dd < bd) then best, bd = j, dd end
      end
    end
  end
  -- (-> the pick-up, and true when it is the return's)
  if not best and Next.rules.returnPickup then
    best = Next.ReturnPickup(list, planned, px, py, pinst, fits)
    return best, best ~= nil
  end
  return best
end

-- The solve's pick, in phases over one solve's state c: candidates (the stop list and add), gatherWindow (the plan's
-- next stops), gatherExtras (quests behind you, below the floor, early hand-ins, a later visit, vendors), setNeeds,
-- trimStops, solveStops (the order) and choosePick (what goes on the card). c: { E, St, list, planned, px, py, pinst,
-- here, load, cap, roomInLog, sig, now, holdPlanned, holdAt, stops, byStep, add, leavesZone, count, scanEnd, wload, ... }

-- the stops and the one way into them, add(j, extra) -> the stop, or nil (not one now)
-- a pick-up from a giver the card must not send you to now (Avail.GiverOff: unfriendly to you, or you said they have
-- nothing for you at this level): never an extra, nor taken before the plan's own step
local function giverOff(s) return s.k == "accept" and s.npc ~= nil and ns.Avail ~= nil and ns.Avail.GiverOff ~= nil and ns.Avail.GiverOff(s.npc) end
Next.GiverOff = giverOff
local function candidates(c)
  local E, list, planned, px, py, pinst = c.E, c.list, c.planned, c.px, c.py, c.pinst
  local byStep = {}
  -- Staying in your zone: an extra - a quest behind you, an early hand-in, a stop added to the route - never takes you
  -- out of the zone you are in while your path still has steps here, unless its quest starts a chain for this zone.
  -- The plan's own trips to its next zone are not extras: they go as planned.
  local myMap = c.here[1]
  local myZone = myMap and ns.Util and ns.Util.ZoneEN and ns.Util.ZoneEN(myMap) -- (the plan's name for it, any client)
  local function inMyZone(s)
    if not myMap or not s.m then return true end
    return s.m == myMap or (s.zone ~= nil and s.zone == myZone)
  end
  local moreHere -- (lazy) your path has a step to do in this zone, from the plan's step on
  local function pathHasMoreHere()
    if moreHere == nil then
      moreHere = false
      for j = planned, math.min(#list, planned + Next.SCAN) do
        local t = list[j]
        if t.m and inMyZone(t) and E.Status(j) == "todo" then moreHere = true; break end
      end
    end
    return moreHere
  end
  -- (the map the plan goes on in: its next own step to do with a place - where its trip takes you, when its next step
  -- is one)
  local nextMap
  local function planMap()
    if nextMap == nil then
      nextMap = false
      for j = planned, math.min(#list, planned + Next.SCAN) do
        local t = list[j]
        if t.m and not t.inserted and not t.unknown and E.Status(j) == "todo" then nextMap = t.m; break end
      end
    end
    return nextMap
  end
  local function leavesZone(s)
    if inMyZone(s) or not pathHasMoreHere() then return false end
    -- (where the plan itself goes next is no leaving: from Stormwind, the flight path at Sentinel Hill the route took in
    -- for the plan's trip to Westfall was never weighed, and the card rode past it to Agent Kearnen in the far corner)
    if s.m and s.m == planMap() then return false end
    return not Next.ChainsInto(s.q, myMap, myZone)
  end
  local function add(j, extra)
    -- (a stop you said "not now" to stays out while you're still here: a plan step waits for its own place in the plan)
    if extra and extra.opt and isDismissed(j, px, py, pinst) then return nil end
    if extra and extra.opt and leavesZone(list[j]) then return nil end
    local s = list[j]
    local w = wpos(s)
    -- (an objective takes the planner's expected s.work; the flat guess only when a step lacks it)
    local service = (s.k == "obj" and tonumber(s.work)) or Next.SERVICE[s.k] or 15
    local stop = { id = j, step = j, st = s, w = w, m = s.m, x = s.x, y = s.y, service = service,
      load = (s.k == "accept" and 1) or (s.k == "turnin" and -1) or 0,
      giver = (s.k == "accept" or s.k == "turnin") and s.npc or nil } -- (one conversation per giver: Horizon.SAME_GIVER)
    for k, v in pairs(extra or {}) do stop[k] = v end
    local stops = c.stops -- (the list trimStops left: what is added later goes there)
    stops[#stops + 1] = stop; byStep[j] = stop
    return stop
  end
  c.stops, c.byStep, c.add, c.leavesZone = {}, byStep, add, leavesZone
end

-- the plan's next stops you can do now (a step that isn't a place - grind to a level, a note - ends the window there:
-- it is done where it stands in the plan)
local function gatherWindow(c)
  local E, list, planned, px, py, pinst, add, cap = c.E, c.list, c.planned, c.px, c.py, c.pinst, c.add, c.cap
  local holdPlanned, holdAt, count, scanEnd = c.holdPlanned, c.holdAt, 0, planned
  -- (you're already where the plan goes after this trip: start from there - see Next.LocalBlock)
  local from = planned
  Next.rejoin = nil
  if c.onTrip then
    local j0, gated
    if Next.rules.localBlock then j0, gated = Next.LocalBlock(list, planned, c.here[1]) end
    -- (priced by the plan's clock: here first only when it doesn't lose against the plan's way. A plan without a clock -
    -- nothing to price it by - takes the block the old bounds found, or none)
    if j0 then
      local loses = Next.useClock and Next.RejoinLoses(list, planned, j0, { w = { px, py, pinst }, m = c.here[1], x = c.here[2], y = c.here[3] })
      if loses == nil then j0 = gated elseif loses then j0 = nil end
    end
    if j0 then from = j0; holdPlanned, holdAt = false, nil; Next.rejoin = { at = j0, trip = planned } end
  elseif px then
    local j0, reach
    -- (on a zone route the zone is the visit; on the plan, its visit to the zone you are in, away from its towns - the hub
    -- loop, the order of a town's stops, is the plan's to keep: Next.VisitNear's planVisit)
    if Next.rules.visitNear and BeelineData and not (BeelineData.dungeon or BeelineData.special or BeelineData.branch) then
      j0 = Next.VisitNear(list, planned, px, py, pinst, c.here, not BeelineData.zoneRoute); reach = j0 and Next.VISIT_FAR
    end
    if j0 then from = j0; Next.rejoin = { at = j0, wait = planned, reach = reach } end
  end
  -- (the log as the window fills it, in plan order: a pick-up past the room left ends the window like a full log, so
  -- the window always has one feasible order - the plan's own; otherwise the solve can be infeasible)
  -- (and one slot reserved for a pick-up of this town before you head out, Next.PickupFirst - until the window takes
  -- a pick-up here itself: then that one goes first, below)
  local pfAny = c.roomInLog and Next.rules.pickupFirst and Next.PickupFirst(list, planned, planned, px, py, pinst)
  local reserve = pfAny and 1 or 0
  local hereYd2 = Next.HERE_YD ^ 2
  local wload = c.load
  local inWin, byStep = {}, c.byStep -- (quests the window picks up: their work and hand-in come in too, below)
  local function allObjsIn(q, before)
    for _, o in ipairs(E.ObjStepsOf(q)) do
      if o < before and not byStep[o] and E.Status(o) ~= "done" then return false end
    end
    return true
  end
  -- (the plan's step a hand-in not finished yet, with no step of its quest's work left to do: nothing to wait there for)
  local ps = list[planned]
  local planNotReady = ps and ps.k == "turnin" and E.Status(planned) == "notready" and ps.q and allObjsIn(ps.q, planned) or false
  for j = from, math.min(#list, from + Next.SCAN) do
    if j % 8 == 0 then ns.MaybeYield() end
    local s = list[j]
    -- (the trip the plan holds at, Engine.Compute - quests here wait for your level or log room: the window ends there
    -- so the solve can't fly you past the hold)
    if s == E.levelHold then break end
    local st = E.Status(j)
    scanEnd = j
    -- the work and the hand-in of a quest the window picks up: not doable yet ("blocked": not in your log), but the
    -- plan's stops all the same, after their pick-up (setNeeds). Left out, the window
    -- saw only pick-ups, and flying away from them looked free: from Searing Gorge the Blasted Lands' pick-ups came
    -- before the Hinterlands' (the plan's next zone), then the Hinterlands, then back to the Blasted Lands for the work.
    -- (a hand-in only once every objective of its quest left to do is in the window: never one that can't be done)
    if st == "blocked" and s.q and inWin[s.q] and not s.inserted and wpos(s) and not s.unknown
      and ((s.k == "obj" and not E.InsideOf(s)) or (s.k == "turnin" and allObjsIn(s.q, j))) then
      add(j, { plan = j })
      if s.k == "turnin" then wload = wload - 1 end
      count = count + 1
      if count >= Next.WINDOW then break end
    elseif st == "todo" and j ~= planned and giverOff(s) then
      -- (a pick-up from a giver who won't talk to you, or has nothing for you now: passed over, never taken early - the plan's
      -- own step there still shows, and its "nothing for you" then judges the rest)
    elseif st == "todo" then
      -- (a pick-up whose earlier chain quest isn't handed in is not offered yet: it waits where the plan has it)
      if Next.KIND[s.k] and wpos(s) and (s.k ~= "accept" or ((not E.Available or E.Available(j)) and wload + ((j == pfAny) and 0 or reserve) < cap)) then
        -- (a slot is freed only by a plan hand-in: an inserted one is a prize the solve may leave)
        if s.k == "accept" and reserve > 0 then
          local w = wpos(s)
          if j == pfAny or (w[3] == pinst and (w[1] - px) ^ 2 + (w[2] - py) ^ 2 <= hereYd2) then reserve = 0 end
        end
        if s.k == "accept" then wload = wload + 1 elseif s.k == "turnin" and not s.inserted then wload = wload - 1 end
        -- an off-plan stop the route only took in (a finished quest's hand-in, a side quest's objective): a prize, not a
        -- must (Next.Prize: worth the trip back it saves, or its XP when the plan never passes again).
        if s.inserted then
          add(j, { prize = Next.Prize(list, s, planned), opt = true })
        elseif Next.taken == s and not (E.BehindYou and E.BehindYou(s)) then
          -- the quest from behind you the card shows (Next.taken): it is "to do" only because the card took it - still a
          -- prize, as it was before the card took it. As a must here it lost its prize while every other quest from behind
          -- kept theirs: whichever wasn't on the card looked better, and the card flipped between two of them at every
          -- step you walked (Anything of Value <-> The Cook in the Cage, Stranglethorn)
          add(j, { prize = Next.Prize(list, s, planned, true), opt = true, behind = true })
        else
          add(j, { plan = j })
          if s.q and s.k == "accept" then inWin[s.q] = true end
          count = count + 1
        end
        if count >= Next.WINDOW then break end
      elseif isTrip(s) then
        if count == 0 and not holdAt then holdAt = j end -- (the trip comes before any stop: it's what's next)
      else
        -- (a grind, a note, a dungeon run - a step with no place first: it stays the plan's step, unless a prize close by
        -- is worth doing before it - a quest worth XP right here beats grinding)
        if count == 0 then holdPlanned = true; holdAt = holdAt or j end
        break
      end
    elseif st == "wait" and E.WaitsForHandIn(s) then
      -- (a pick-up waiting for a quest in your log to be handed in: not offered yet, it ends the window - unless nothing
      -- came before it and the plan's step is a hand-in you can't do yet, its work behind you: then nothing ahead can
      -- come before that wait, and the window goes on past the pick-up for the work that can)
      if not (count == 0 and planNotReady) then
        if count == 0 then holdPlanned = true; holdAt = holdAt or j end
        break
      end
    end
  end
  c.holdPlanned, c.holdAt, c.count, c.scanEnd, c.wload, c.from = holdPlanned, holdAt, count, scanEnd, wload, from
end

-- the quest-giver you stand at -> their name, or nil: the nearest of the one the card had you at (its last pick) and
-- the plan's step just done there (within Next.PASS_NEAR), and a giver of the window's own pick-ups and hand-ins you
-- stand beside (Next.AT_GIVER). Their other pick-ups and hand-ins you can do now come before the next giver's
-- (Horizon.SAME_GIVER). The nearest, not the card's last pick first: Shadowglen's givers stand 45 yd apart, and the
-- one the card had named was "the giver you're at" for a player who had walked to the other
local function giverHere(c)
  local px, py, pinst = c.px, c.py, c.pinst
  local g, gd2
  local function at(s, r)
    if not (s and (s.k == "accept" or s.k == "turnin") and s.npc) then return end
    local w = wpos(s)
    local d2 = w and w[3] == pinst and (w[1] - px) ^ 2 + (w[2] - py) ^ 2
    if d2 and d2 <= r ^ 2 and (not gd2 or d2 < gd2) then g, gd2 = s.npc, d2 end
  end
  at(last and last.pickStep, Next.PASS_NEAR)
  local j = c.planned - 1
  if j >= 1 and c.E.Status(j) == "done" then at(c.list[j], Next.PASS_NEAR) end
  for _, st in ipairs(c.stops or {}) do if st.plan then at(st.st, Next.AT_GIVER) end end
  -- (and the plan's steps to do before the window's start, when it started past them: Next.VisitNear, Next.LocalBlock)
  for j2 = c.planned, math.min((c.from or c.planned) - 1, c.planned + Next.SCAN) do
    if c.E.Status(j2) == "todo" then at(c.list[j2], Next.AT_GIVER) end
  end
  return g
end

-- the extras: prizes the solve may take on the way
local function gatherExtras(c)
  local E, St, list, planned, px, py, pinst, add, byStep, leavesZone = c.E, c.St, c.list, c.planned, c.px, c.py, c.pinst, c.add, c.byStep, c.leavesZone
  -- quests the built-in plan passed as behind you (you joined it further on) that are right here and still worth XP at
  -- your level: the plan never comes back for them, so a pick-up is worth its XP at your rate, less the work still to
  -- do for it (Next.Prize, Next.BehindPrize). Once taken, its objectives and hand-in come back to the route by
  -- themselves (a quest in your log is never behind you). In your zone only (leavesZone).
  if E.BehindYou and E.QuestXP and Next.rules.behind then
    local L = (UnitLevel and UnitLevel("player")) or 1
    -- (the nearest Next.BEHIND_MAX within Next.BEHIND_YD; level bounds: Next.BehindLevelOk, the price decides the rest)
    local found = {}
    -- (only those near enough to be one: acceptsNear)
    local accepts = c.roomInLog and pinst and acceptsNear(list, px, py, pinst, last and last.pick) or {}
    for x = 1, #accepts do
      ns.MaybeYield()
      local j = accepts[x]
      local s = list[j]
      -- (a pick-up you walked away from, Engine.Stale: behind you too, whatever its level - a quest at your level, -1)
      local stale = E.Stale and j < planned and E.Stale(list, j)
      if s.q and tonumber(s.level) and (stale or Next.BehindLevelOk(s.level, L)) and not byStep[j] then
        local w = wpos(s)
        local d2 = w and w[3] == pinst and (w[1] - px) ^ 2 + (w[2] - py) ^ 2
        -- (the one on the card reaches further, Next.BEHIND_KEEP: no flipping at the edge)
        local reach = (last and last.pick == j) and Next.BEHIND_YD * Next.BEHIND_KEEP or Next.BEHIND_YD
        -- (and not outlevelled, Engine.Outlevelled: a gray pick-up that leads nowhere is no extra)
        if d2 and d2 <= reach ^ 2 and not leavesZone(s) and not St.OnQuest(s.q) and not St.IsCompleted(s.q) and not (E.Outlevelled and E.Outlevelled(s)) then
          local prize = Next.Prize(list, s, planned, true)
          -- (or the one the card took, Next.taken: taking it makes BehindYou false, which would drop it from its own
          -- candidates; and only one that taking makes a step to do, Engine.TodoIfTaken - e.g. not a spent breadcrumb)
          if prize > 0 and (E.BehindYou(s) or Next.taken == s or stale) and (not E.Available or E.Available(j)) and not (ns.Nope(s.q)) and not giverOff(s)
            and (not E.TodoIfTaken or E.TodoIfTaken(j)) then
            found[#found + 1] = { j = j, d2 = d2, prize = prize }
          end
        end
      end
    end
    table.sort(found, function(a, b) return a.d2 < b.d2 end)
    for k = 1, math.min(Next.BEHIND_MAX, #found) do add(found[k].j, { prize = found[k].prize, opt = true, behind = true }) end
    -- (and the one on the card while it still qualifies, even if no longer among the nearest: the margin needs it)
    if last and last.pick and not byStep[last.pick] then
      for _, fd in ipairs(found) do if fd.j == last.pick then add(fd.j, { prize = fd.prize, opt = true, behind = true }); break end end
    end
  end
  -- the steps below your place in the plan for quests in your log (Engine.BelowFloor: one you took up again from the
  -- part you passed): extras, close by and worth it - they don't pull your place back
  if E.BelowFloor and Next.rules.belowFloor then
    for _, j in ipairs(E.BelowFloor(planned, 12)) do
      local s = list[j]
      if not byStep[j] then
        local w = wpos(s)
        local reach = (last and last.pick == j) and Next.BEHIND_YD * Next.BEHIND_KEEP or Next.BEHIND_YD
        if w and w[3] == pinst and (w[1] - px) ^ 2 + (w[2] - py) ^ 2 <= reach ^ 2 and not leavesZone(s) then
          local prize = Next.Prize(list, s, planned, true)
          if prize > 0 then add(j, { prize = prize, opt = true, behind = true }) end
        end
      end
    end
  end
  -- a place you chose by a step (Go to Hyjal: ns.char.join.at) skips a stretch: the quests in your log from it are behind
  -- you (Engine.BehindYou), and their hand-ins (finished) and objectives come back here as stops on the way - when close
  -- (Next.BEHIND_YD), never from far away (Felnok Steelspring's hand-in in Everlook held the card in Dun Morogh)
  local jn = ns.char and ns.char.join
  if jn and jn.at and E.BehindYou then
    for j = planned - 1, math.max(1, planned - 400), -1 do
      local s = list[j]
      local q = s.q
      if q and q > 0 and (s.k == "turnin" or s.k == "obj") and not byStep[j] and not s.unknown and St.OnQuest(q) and not St.IsCompleted(q) then
        local open
        if s.k == "turnin" then open = St.QuestReady(q)
        else local o = E.ObjectiveFor and E.ObjectiveFor(s); open = o ~= nil and not o.finished and not St.QuestReady(q) end
        local w = open and wpos(s)
        local reach = (last and last.pick == j) and Next.BEHIND_YD * Next.BEHIND_KEEP or Next.BEHIND_YD
        if w and w[3] == pinst and (w[1] - px) ^ 2 + (w[2] - py) ^ 2 <= reach ^ 2 and not leavesZone(s) and E.BehindYou(s, true) then
          local prize = Next.Prize(list, s, planned, true)
          if prize > 0 then add(j, { prize = prize, opt = true, behind = true }) end
        end
      end
    end
  end
  -- finished quests whose hand-in is further on in the plan but near you now: a prize worth the trip back it saves
  -- (Next.Prize). Next.NEAR_READY only bounds the candidates: the price decides.
  local turnins = stepsOfKind(list).turnin
  for x = after(turnins, c.scanEnd), #turnins do
    ns.MaybeYield()
    local j = turnins[x]
    local s = list[j]
    if s.q and St.QuestReady(s.q) and not byStep[j] then
      local w = wpos(s)
      if w and w[3] == pinst and (w[1] - px) ^ 2 + (w[2] - py) ^ 2 <= Next.NEAR_READY ^ 2 and E.Status(j) == "todo"
        and (isHub(list, s) or chainsOnHere(list, s)) then
        add(j, { prize = Next.Prize(list, s, planned), opt = true, early = true, chain = not isHub(list, s) or nil })
      end
    end
  end
  -- the giver you stand at (giverHere): their pick-ups and hand-ins the plan has further on in this visit, past where the
  -- window stopped, that you can do now. The window ends at a pick-up that waits for a hand-in: after an early hand-in
  -- at Argo Brinewhistle the card went to Gray Dawnbright beside him and came back for Argo's next quest (Riverglades).
  -- Leaving one costs its stop and carrying it: Horizon.SAME_GIVER then takes it while you're talking to them
  -- The same for the plan's steps the window started past (Next.VisitNear / Next.LocalBlock: it starts at work near you
  -- when the plan's next step is far): Zephras Isle, a skyborne druid at 1 at Rorian the Dayseeker with Harmony in
  -- Balance finished - its hand-in, step 12, came before the window's start at the Cirrusfly Queen (step 20), so it was
  -- no stop at all, and the card stayed on Halaan Hawk-Eye's hand-in 58 yd off
  c.giver = giverHere(c)
  if c.giver then
    local function ofGiver(j, s, w)
      if s.npc == c.giver and not byStep[j] and s.q and E.Status(j) == "todo" and (w[1] - px) ^ 2 + (w[2] - py) ^ 2 <= Next.PASS_NEAR ^ 2 and not giverOff(s)
        and ((s.k == "turnin" and St.QuestReady(s.q)) or (s.k == "accept" and c.roomInLog and (not E.Available or E.Available(j)))) then
        add(j, { prize = serviceOf(s) + Next.CARRY, opt = true, sameGiver = true })
      end
    end
    local yd2 = Next.SAME_PLACE ^ 2
    for j = c.scanEnd + 1, math.min(#list, planned + Next.SCAN) do
      local s = list[j]
      if isTrip(s) then break end
      local w = wpos(s)
      if w then
        if w[3] ~= pinst or (w[1] - px) ^ 2 + (w[2] - py) ^ 2 > yd2 then break end -- (the plan leaves this place: its visit ends)
        ofGiver(j, s, w)
      end
    end
    for j = planned, math.min((c.from or planned) - 1, planned + Next.SCAN) do
      local s = list[j]
      local w = s.npc and wpos(s)
      if w and w[3] == pinst then ofGiver(j, s, w) end
    end
  end
  -- a later visit the plan makes to where you are now, all of which you can do now: done now, the trip back for it
  -- goes (a trip to steps that are all done is passed - Engine statusRaw). Worth that trip (Next.VisitHere)
  local visit = Next.rules.visitHere and Next.VisitHere(list, planned, planned + 1, c.here[1], px, py, pinst)
  if visit then
    local share = visit.saves / #visit.now
    for _, j in ipairs(visit.now) do
      -- (left for the plan's visit it costs the stop, carrying it, and its share of the trip there - the visit's way in
      -- and out is the trip, so it isn't priced again as a detour of its own; its XP isn't at stake: the visit does it)
      local prize = serviceOf(list[j]) + Next.CARRY + share
      local st = byStep[j]
      -- (one of the plan's own next stops already: it may now come before the trip - not one you said "not now" to)
      if st then
        if not isDismissed(j, px, py, pinst) then
          st.visit, st.early = true, true
          -- (an extra already - a finished quest's early hand-in, priced by its XP: the visit's price too. Package for
          -- Thurman, a level-2 delivery for a human 6 in Stormwind ahead of the plan's trip there: the visit's pick-ups
          -- and other hand-ins were done now, its last hand-in kept the 40 s its gray XP pays - the card walked back to
          -- Elwynn and the plan's own visit sent the player to Stormwind again for it)
          if st.opt and (st.prize or 0) < prize then st.prize = prize end
        end
      else
        add(j, { prize = prize, opt = true, early = true, visit = true })
      end
    end
  end
  -- your bags filling up: the vendors of this map as prizes, worth more the closer you are to
  -- looting nothing - the solve fits the visit in where it costs least (a town you pass anyway), and the card's errand
  -- line says which vendor and when (Errands.lua)
  Next.vendor = nil
  local stops = c.stops
  local E2 = ns.Errands
  local free = E2 and E2.FreeSlots and E2.FreeSlots()
  local bagPrize = free and Next.BAG_PRIZE[math.max(0, free)] or 0
  local vm = c.here and c.here[1]
  if bagPrize > 0 and vm and ns.VENDORS and ns.VENDORS[vm] then
    local near = {}
    for vi, v in ipairs(ns.VENDORS[vm]) do
      local vx, vy, vinst = HBD:GetWorldCoordinatesFromZone(v[1], v[2], vm)
      if vx and vinst == pinst then near[#near + 1] = { vi = vi, v = v, d = (vx - px) ^ 2 + (vy - py) ^ 2, w = { vx, vy, vinst } } end
    end
    table.sort(near, function(a, b) return a.d < b.d end)
    for k = 1, math.min(3, #near) do
      local n = near[k]
      stops[#stops + 1] = { id = "vendor" .. n.vi, vendor = n.v, w = n.w, m = vm, x = n.v[1], y = n.v[2], service = 25, load = 0, prize = bagPrize, opt = true }
    end
  end
end

-- pick-up before objectives before hand-in, among the stops in the window
local function setNeeds(stops, list)
  local acceptOf, objsOf = {}, {}
  for _, st in ipairs(stops) do
    local s = st.step and list[st.step] -- (a vendor is no step of the plan)
    if s and s.q then
      if s.k == "accept" then acceptOf[s.q] = st.id
      elseif s.k == "obj" then objsOf[s.q] = objsOf[s.q] or {}; table.insert(objsOf[s.q], st.id) end
    end
  end
  for _, st in ipairs(stops) do
    local s = st.step and list[st.step]
    if s and s.q and (s.k == "obj" or s.k == "turnin") then
      local needs = {}
      if acceptOf[s.q] then needs[#needs + 1] = acceptOf[s.q] end
      if s.k == "turnin" then for _, o in ipairs(objsOf[s.q] or {}) do needs[#needs + 1] = o end end
      st.needs = needs
    end
  end
end

-- (at most Horizon.MAX_CANDIDATES: the planned stops and the card's pick, then the highest prizes - Horizon.Trim)
local function trimStops(c)
  if #c.stops > ns.Horizon.MAX_CANDIDATES then
    c.stops = ns.Horizon.Trim(c.stops, ns.Horizon.MAX_CANDIDATES, c.cst or (last and last.pick))
    local kept = {}
    for _, st in ipairs(c.stops) do kept[st] = true end
    for j, st in pairs(c.byStep) do if not kept[st] then c.byStep[j] = nil end end
  end
end

-- the plan's own step stands - unless it's a stop the route only took in (the solve didn't think it worth it) or isn't
-- one you can do now (a hand-in not finished yet): then the step that holds (the trip, the grind), or the plan's next
-- one you can do
local function keepPlanned(c)
  local list, planned, E = c.list, c.planned, c.E
  Next.taken = nil -- (back on the plan's step: no quest from behind you on the card)
  -- (a hand-in you can't do yet stays: the card says what it needs - "Not finished" with the objective bars)
  if list[planned].inserted then
    local alt = c.holdAt
    if not alt then for j = planned + 1, math.min(#list, planned + Next.SCAN) do if not list[j].inserted and E.Status(j) == "todo" then alt = j; break end end end
    return alt
  end
  return nil
end
-- (a vendor isn't a step of the plan: the card shows the plan's next step and its errand line says the vendor - now,
-- or after the stops before it)
local function firstStep(r)
  local first, fs
  -- (the plan's way goes on at a step the window left out: its own step stands - Horizon's hold)
  if r.hold then return nil end
  for k, s in ipairs(r.seq or {}) do
    if s.vendor and not Next.vendor then Next.vendor = { v = s.vendor, before = k - 1 } end
    if s.step and not first then first, fs = s.step, s end
  end
  return first, fs
end

-- The plan's clock (tools/plan-clock.js writes dt, dd and qt into a built-in plan's steps): the plan's time from any of
-- its steps to any later one, summed per list generation (an inserted stop has none: it is no part of the plan's time).
-- Next.useClock = false: the window's own plan-order tail, as before (and for a plan without the clock).
Next.useClock = true
local clockMemo = setmetatable({}, { __mode = "k" })
local function clockSums(list)
  local m = clockMemo[list]
  if m and m.gen == (list._gen or 0) then return m.S end
  local S = { [0] = 0 }
  for j = 1, #list do S[j] = S[j - 1] + (tonumber(list[j].dt) or 0) end
  clockMemo[list] = { gen = list._gen or 0, S = S }
  return S
end
-- what taking step s out of the plan saves: its detour there (dd) and the stop itself; a step with no place, its work
local function saveOf(s)
  if not tonumber(s.dt) or isTrip(s) then return 0 end
  if s.unknown or not wpos(s) then return tonumber(s.dt) or 0 end
  return (tonumber(s.dd) or 0) + serviceOf(s)
end
-- Already where the plan comes back to after its next trip (Next.LocalBlock: its next step is a trip, then an errand
-- elsewhere, then steps right here): is doing the steps here first, then the trip and the errand, really shorter by
-- the plan's clock? Both ways end where the plan goes on after the steps here (jn):
--   the plan's:  to the trip's first stop (k1), then the plan's own time from there to jn (the errand, the way back here,
--                the steps here, on to jn)
--   here first:  the steps here (j0 .. jend), the way to k1, the errand (k1 .. ep), and from its end straight on to jn
-- A step of this visit that waits on the errand (its quest is picked up, worked or handed in there, or a pick-up whose
-- earlier quest is handed in there) can't come first: the plan comes back here for it anyway, so the trip back stays,
-- and doing the rest now saves only what each of those stops costs the plan where it has them (dd and the stop):
--   here first:  the steps here that don't wait (A), the way to k1, then the plan's own time from k1 to jn less A's saves
-- So does a step of the visit you can't do now (it waits for your level, a log slot or its quest, which isn't picked
-- up here): the plan comes back for it, and the visit's steps before the one you'd start at are in the plan's way too.
-- (Troll shaman at 21, two levels behind: Jin'Zil's and the Bloodfury quests, red to you, wait in Stonetalon; Cenarius'
-- Legacy before the trip to Ashenvale was priced as the whole visit done now, and those red steps' 22 min of work as
-- gone from the trip back - here first looked 13 min shorter and lost 8.5.)
-- A step already done is in neither: the visit here ends at its last step not done, and the plan's time between two
-- steps leaves out what each done step between them took (its detour and the stop: saveOf), as the solve's clock does.
-- (Orc warrior at 10: The New Horde, handed in, ended the Sen'jin visit in the Valley of Trials - its walk and the trip
-- on from there were counted, and the hand-ins before the Far Watch errand looked 55 s shorter; they lost 180.)
-- (Shen'dralas > Desolace > Shen'dralas: Fragments of the Pylons is picked up in Shen'dralas and worked in Desolace;
-- priced as done before the trip, the Desolace block first looked 6 min shorter and lost 31.)
-- -> true when here-first is no shorter (the plan's trip stands); false when it is; nil when the plan has no clock there
function Next.RejoinLoses(list, planned, j0, here)
  local E = ns.Engine
  local function located(j) local s = list[j]; return s and not isTrip(s) and not s.unknown and wpos(s) ~= nil end
  local function nextLoc(a, b) for j = a, math.min(#list, b) do if located(j) and E.Status(j) ~= "done" then return j end end end
  local k1 = nextLoc(planned + 1, j0 - 1)
  if not k1 then return nil end
  local m, jend = list[j0].m, j0
  for j = j0 + 1, math.min(#list, j0 + Next.REJOIN_SCAN) do local s = list[j]; if isTrip(s) or (s.m and s.m ~= m) then break end; if E.Status(j) ~= "done" then jend = j end end
  local jn = nextLoc(jend + 1, jend + 40)
  local ep
  -- (the errand's end: the plan's last stop elsewhere before it comes back here - not one of this visit's done steps)
  for j = j0 - 1, k1, -1 do if located(j) and list[j].m ~= m then ep = j; break end end
  if not (jn and ep) then return nil end
  -- (quests the errand moves on: a step of theirs from the trip to the errand's end, not done)
  local errandQ = {}
  for j = planned + 1, ep do local s = list[j]; if s.q and Next.KIND[s.k] and E.Status(j) ~= "done" then errandQ[s.q] = true end end
  -- (pick-ups of this visit you can take now: a quest not in your log is worked here once one of them takes it)
  local takeHere = {}
  for j = ep + 1, jend do local s = list[j]; if s.k == "accept" and s.q and E.Status(j) == "todo" then takeHere[s.q] = true end end
  local function waits(j)
    local s = list[j]
    if not (s.q and Next.KIND[s.k]) then return false end
    local st = E.Status(j)
    if st == "done" then return false end
    -- (a step you can't do now - red to you or below its level, a full log, a dungeon left for later, a quest not
    -- taken here - waits for the plan's own visit: it comes back here for it)
    if st == "wait" or st == "full" or st == "later" or (st == "blocked" and not takeHere[s.q]) then return true end
    if errandQ[s.q] then return true end
    if s.k == "accept" and E.PrereqsOf then for _, x in ipairs(E.PrereqsOf(s.q) or {}) do if errandQ[x] then return true end end end
    return false
  end
  local back = false -- (a step of this visit waits on the errand: the plan comes back here anyway)
  for j = ep + 1, jend do if waits(j) then back = true; break end end
  for _, j in ipairs({ k1, j0, jend, ep, jn }) do if not tonumber(list[j].dt) then return nil end end
  local S = clockSums(list)
  local function at(j) local s = list[j]; return { w = wpos(s), st = s, m = s.m, x = s.x, y = s.y } end
  local function span(a, b) -- (the plan's time from step a to step b, less the done steps between)
    local t = S[b] - S[a]
    for j = a + 1, b - 1 do if E.Status(j) == "done" then t = t - saveOf(list[j]) end end
    return t
  end
  local hearth = E.HearthOk(list[planned], here.m, here.x, here.y)
  local plan = travelSecs(here, at(k1), hearth) + serviceOf(list[k1]) + span(k1, jn)
  local first
  if back then
    -- (the steps here first: j0, then each of the others at its own detour from the way on to k1; the plan from k1 on
    -- without them)
    local saved, walk = saveOf(list[j0]), 0
    for j = j0 + 1, jend do
      if located(j) and E.Status(j) == "todo" and not waits(j) then local v = saveOf(list[j]); saved = saved + v; walk = walk + v end
    end
    first = travelSecs(here, at(j0)) + serviceOf(list[j0]) + walk + travelSecs(at(j0), at(k1), hearth) + serviceOf(list[k1]) + span(k1, jn) - saved
  else
    first = travelSecs(here, at(j0)) + serviceOf(list[j0]) + span(j0, jend) + travelSecs(at(jend), at(k1), hearth) + serviceOf(list[k1])
      + span(k1, ep) + travelSecs(at(ep), at(jn)) + serviceOf(list[jn])
  end
  if ns.Why then ns.Why("next", string.format("rejoin at step %d before the trip: %.0f s here first, %.0f s the plan's way%s", j0, first, plan, back and " (a step here waits on the trip: the plan comes back)" or "")) end
  return first >= plan
end

-- The solve's view of the plan past the window (Horizon's P.clock): for each planned stop of the window, the plan's
-- time from it to the anchor (R) less what the plan won't do in between (steps done, a quest's work whose pick-up isn't
-- coming), and what doing it out of order saves the plan (save); and the first step from the window's start on that the
-- window left out and the plan will do (ex: the plan rejoins there when it comes first). nil: no clock (a plan without
-- one, an inserted planned stop, no anchor).
local function clockFor(c, anchor)
  if not anchor then return nil end
  local E, list, byStep = c.E, c.list, c.byStep
  local A = anchor.j
  if not tonumber(list[A].dt) then return nil end
  local lo = c.from or c.planned
  for _, st in ipairs(c.stops) do
    if st.plan then
      if not tonumber(list[st.plan].dt) or st.plan >= A then return nil end
      if st.plan < lo then lo = st.plan end
    end
  end
  local S = clockSums(list)
  -- forward: which steps the plan will do (their pick-up is coming, their objectives are) and which it won't
  local dead, acceptAhead, objAhead, ex = {}, {}, {}, nil
  for j = lo, A - 1 do
    local s = list[j]
    local st = byStep[j]
    if st and st.plan then
      if s.q and s.k == "accept" then acceptAhead[s.q] = true elseif s.q and s.k == "obj" then objAhead[s.q] = true end
    elseif s.inserted then dead[j] = true -- (a stop the route took in: a prize, never the plan's time)
    elseif st then -- (a plan step the solve may take early as a prize: its price is what it saves here - no rejoin point)
    elseif not isTrip(s) then -- (a trip's time is on the stop it leads to)
      local stat = E.Status(j)
      local will
      if stat == "done" or stat == "later" then will = false
      elseif stat == "blocked" then will = (s.q and acceptAhead[s.q]) or false
      elseif stat == "notready" then will = (s.q and objAhead[s.q]) or false
      else will = true end
      if not will then dead[j] = true
      else
        if s.q and s.k == "accept" then acceptAhead[s.q] = true elseif s.q and s.k == "obj" then objAhead[s.q] = true end
        if not ex and not s.unknown and wpos(s) then ex = j end
      end
    end
  end
  -- backward: the plan's time from each step to the anchor, less the steps it won't do in between
  local R, D = {}, 0
  for j = A - 1, lo, -1 do
    R[j] = S[A] - S[j] - D
    if dead[j] then D = D + saveOf(list[j]) end
  end
  for _, st in ipairs(c.stops) do
    if st.plan then st.R = R[st.plan]; st.save = (tonumber(list[st.plan].dd) or 0) + (st.service or 0) end
  end
  local out = { anchorService = serviceOf(list[A]) }
  if ex then
    local s = list[ex]
    out.ex = { w = wpos(s), st = s, m = s.m, x = s.x, y = s.y, plan = ex, R = R[ex], service = serviceOf(s) }
  end
  return out
end

-- the order of the stops -> true when there is one to solve (c.P, c.res, c.pick, c.pst)
-- How far you are off the plan's way, in seconds: the way to its next step from where you stand, less the plan's own
-- way to it - from its step before (where following the plan has you); after a trip, nothing by a flight master of the
-- map (you landed where it sends you), else all of it. Following the plan it is about nothing; come in at another spot
-- (the Winterspring crossing into Mount Hyjal, the summit's flight path 2,900 yd up the road), joined mid-zone, or
-- ridden off, it is the extra way - on the map of the plan's next step (from another zone, getting there is the trip). The solve's plan-order cost and the card's confusion price fade with it
-- (Horizon.STABLE_FAR to STABLE_GONE): the plan's order is a guide for someone on its way, not someone elsewhere.
function Next.OffWay(c, start)
  local list, planned, E = c.list, c.planned, c.E
  local p1
  for j = planned, math.min(#list, planned + 20) do
    local s = list[j]
    if isTrip(s) then return 0 end -- (the plan's next step is a trip: you go where it goes - the trip's own rules)
    if s.m and not s.unknown and Next.KIND[s.k] and E.Status(j) ~= "done" then p1 = j; break end
  end
  if not p1 then return 0 end
  local t1 = list[p1]
  local w1 = wpos(t1)
  -- (on its map only: from another zone the way there is a trip, and the plan's order is what you head for)
  if not (w1 and start.w and start.m and start.m == t1.m) then return 0 end
  local to1 = { w = w1, st = t1, m = t1.m, x = t1.x, y = t1.y }
  local mine = travelSecs(start, to1)
  local leg = nil
  for j = p1 - 1, math.max(1, p1 - 30), -1 do
    local s = list[j]
    -- (after a trip: by a flight master of this map you are where it lands you - the plan's way on from there is its own;
    -- anywhere else on the map you came in elsewhere, and all the way to its next step is extra)
    if isTrip(s) then if townAt(start.m, start.w) then return 0 end; leg = 0; break end
    local w = s.m and not s.unknown and Next.KIND[s.k] and wpos(s)
    -- (its step before on another map: the way in is the trip planner's, a search a solve can't afford (perf) - on the way)
    if w and s.m ~= t1.m then return 0 end
    if w then leg = travelSecs({ w = w, st = s, m = s.m, x = s.x, y = s.y }, to1); break end
  end
  if not leg then return 0 end -- (no step of the plan before it to say where its way comes from: on it)
  return math.max(0, mine - leg)
end

local function solveStops(c)
  local E, list, scanEnd, px, py, pinst = c.E, c.list, c.scanEnd, c.px, c.py, c.pinst
  -- the plan's first stop past the window: where the window leads on to
  local anchor
  for j = scanEnd + 1, math.min(#list, scanEnd + 40) do
    ns.MaybeYield()
    local w = wpos(list[j])
    if w and E.Status(j) ~= "done" then local s = list[j]; anchor = { w = w, st = s, m = s.m, x = s.x, y = s.y, j = j }; break end
  end
  local here = c.here
  local start = { w = { px, py, pinst }, m = here[1], x = here[2], y = here[3] }
  -- (a pick-up in this town to take before heading out - Next.PickupFirst - is a stop even when the window stopped at
  -- the plan's step; a must stop only with a slot left after the window's own, or no order fits)
  local byStep, cap = c.byStep, c.cap
  c.fits = function(j) return byStep[j] ~= nil or c.wload < cap end
  local pf, back = nil, false
  if c.roomInLog and Next.rules.pickupFirst then pf, back = Next.PickupFirst(list, c.planned, c.planned, px, py, pinst, c.fits) end
  if pf and not byStep[pf] then c.add(pf, { plan = pf }); c.wload = c.wload + 1 end
  -- (one the plan comes back here for says so on the card: "pick it up before you head out")
  if pf and back and byStep[pf] then byStep[pf].pickupFirst = true end
  c.pf = pf
  if #c.stops == 0 then
    local j = Next.HubStop(c, c.planned)
    if not j or not c.add(j, {opt=true}) then return false end
  end
  -- (the hearthstone from here: not with one of the plan's stops around you - Engine.HearthOk)
  local nearYd2 = ((ns.Engine.HEARTH_NEAR_YD) or 600) ^ 2
  local hearth = true
  for _, st in ipairs(c.stops) do
    local w = st.plan and st.w
    if w and w[3] == pinst and st.m == here[1] and (w[1] - px) ^ 2 + (w[2] - py) ^ 2 <= nearYd2 then hearth = false; break end
  end
  local function travel(a, b) return travelSecs(a, b, hearth) end
  c.offWay = Next.OffWay(c, start)
  if c.offWay > ns.Horizon.STABLE_FAR and ns.Why then ns.Why("next", string.format("off the plan's way by %.0f s: its order counts %s", c.offWay, c.offWay >= ns.Horizon.STABLE_GONE and "for nothing" or "less")) end
  local P = { start = start, stops = c.stops, anchor = anchor, travel = travel, load = c.load, cap = cap, giver = c.giver or giverHere(c), offWay = c.offWay }
  P.clock = Next.useClock and clockFor(c, anchor) or nil
  Next.lastP, Next.lastBy, Next.whyNotMemo = P, byStep, {} -- (for Next.WhyNot: "why not that step?")
  local res = ns.Horizon.Solve(P)
  local pick, pst = firstStep(res)
  if pst then res.first = pst end
  c.P, c.res, c.pick, c.pst = P, res, pick, pst
  return true
end

-- the plan's step stands (keepPlanned), and the step the card then really shows is what is remembered as its pick. It
-- remembered the plan's step while keepPlanned passed an added stop for the plan's next own step: the card held "the
-- last pick" while each solve ran, then took the solve's answer - back and forth between the two (A Little Slime Goes a
-- Long Way, a hand-in added in Ironforge, and The Sunken Temple in Feralas). stand: the plan's step itself stands, an
-- added stop too - kept over a pick on another continent, or over one under its confusion price: passing it for the
-- plan's next own step would put that very pick (Feralas) on the card after all.
local function holdPlan(c, res, stand)
  local list, planned = c.list, c.planned
  local alt
  if stand then Next.taken = nil else alt = keepPlanned(c) end
  local shown = alt or planned
  Next.res = res; last = { sig = c.sig, at = c.now, res = res, pick = shown, pickStep = list[shown] }
  return alt
end

-- what goes on the card: the plan's step held, the pick on the card kept by a margin, a pick-up of this town first
Next.READY_SLACK = 150 -- yards: a finished hand-in at most this much further than the pick-up the card is on goes first
Next.READY_ONWAY = 150 -- ...unless the pick-up is on the way there: going by it costs less than this over going straight
Next.READY_NEAR = 900 -- yards (walk): ...and only hand-ins this near, on your map (out in the field: a hand-in run across the
-- continent is the plan's and the solver's, not this rule's - a troll shaman in Un'Goro was sent to The Barrens)
-- the card on a fresh pick-up (step i: its quest not in your log) -> the step of a hand-in of yours to do first, or nil:
-- a quest in your log, finished, its hand-in on the route still to do, on your map within READY_NEAR, at most READY_SLACK
-- further than the pick-up by the walk, and the pick-up not on the way to it (the nearest such)
function Next.ReadyFirst(list, i, c)
  local s = i and list[i]
  if not (s and s.k == "accept" and s.q and s.q > 0) then return nil end
  local St, E = ns.State, ns.Engine
  if St.OnQuest(s.q) then return nil end
  local px, py, pinst = c.px, c.py, c.pinst
  local me = c.here and c.here[1] and { m = c.here[1], x = c.here[2], y = c.here[3], w = { px, py, pinst } } or nil
  if not (me and s.m == me.m) then return nil end
  local dp = walkLine(me, s, px, py, pinst)
  if not dp or dp > Next.READY_NEAR + Next.READY_SLACK then return nil end
  local sw = wpos(s)
  local best, bd
  local turnins = stepsOfKind(list).turnin
  for x = 1, #turnins do
    local j = turnins[x]
    local t = list[j]
    if t.q and t.q > 0 and St.OnQuest(t.q) and St.QuestReady(t.q) and E.Status(j) == "todo" then
      local dh = walkLine(me, t, px, py, pinst)
      local tw = wpos(t)
      if dh and tw and t.m == me.m and dh <= Next.READY_NEAR and dh <= dp + Next.READY_SLACK and (not bd or dh < bd) then
        -- (on the way: by the pick-up to the hand-in, a straight line from it, against going straight)
        local via = dp + math.sqrt((sw[1] - tw[1]) ^ 2 + (sw[2] - tw[2]) ^ 2)
        if via - dh > Next.READY_ONWAY then best, bd = j, dh end
      end
    end
  end
  return best
end

-- Standing at a quest-giver (Next.AT_GIVER) who has the plan's work for you now - a pick-up or hand-in of the window
-- (st.plan) or of the plan's visit here (st.sameGiver), offered, its needs met, room in the log - all of it is done
-- before the card walks you anywhere else. -> the stop ids of that giver's work, or nil (no such giver); and true when
-- the solve's first stop is already theirs. Nothing else kept a farther stop from coming first: an early hand-in's
-- prize, the card's commitment to the stop it showed, its margin for a stop in the same place. Shadowglen (night elf
-- priest, level 2): The Balance of Nature handed in at Conservator Ilthalaine, the card held Tarindrella's hand-in 45 yd
-- off ("on the way"), then sent the player back for Ilthalaine's Hallowed Sigil and The Balance of Nature part 2 -
-- offered all along where they stood.
function Next.AtGiver(c, first)
  local St, E, byStep, px, py, pinst = ns.State, c.E, c.byStep, c.px, c.py, c.pinst
  local A2 = Next.AT_GIVER ^ 2
  local cands, g, gd2 = {}, nil, nil
  for _, st in ipairs(c.stops) do
    local s, w = st.st, st.w
    if s and s.npc and (s.k == "accept" or s.k == "turnin") and (st.plan or st.sameGiver) and not st.behind
      and w and w[3] == pinst and s.q then
      local d2 = (w[1] - px) ^ 2 + (w[2] - py) ^ 2
      local ok = d2 <= A2 and (c.load or 0) + (st.load or 0) <= (c.cap or 25) and E.Status(st.step) == "todo" and not giverOff(s)
        and (s.k ~= "turnin" or St.QuestReady(s.q)) and (s.k ~= "accept" or not St.OnQuest(s.q))
      -- (its needs met now: no stop it waits for is still among the stops)
      if ok then for _, id in ipairs(st.needs or {}) do if byStep[id] then ok = false; break end end end
      if ok then
        cands[#cands + 1] = st
        if not gd2 or d2 < gd2 then g, gd2 = s.npc, d2 end
      end
    end
  end
  if not g then return nil end
  -- (the solve's first stop already at that giver: their work comes first as it is)
  local fw = first and first.w
  local already = first and first.giver == g and fw and fw[3] == pinst and (fw[1] - px) ^ 2 + (fw[2] - py) ^ 2 <= A2 or false
  local ids = {}
  for _, st in ipairs(cands) do if st.st.npc == g then ids[#ids + 1] = st.id end end
  return ids, already
end

local function choosePick(c)
  -- (a trip the card took on while this solve ran - it runs over frames, Next.PickAsync - holds it too)
  if not c.C and Next.commit and Next.commit.trip then c.C = Next.commit end
  local E, list, planned, px, py, pinst, byStep, P = c.E, c.list, c.planned, c.px, c.py, c.pinst, c.byStep, c.P
  local res, pick, pst, sig, now = c.res, c.pick, c.pst, c.sig, c.now
  do
    local pw = wpos(list[planned])
    if pst and pst.w and pw and pst.w[3] ~= pinst and pw[3] == pinst then
      if ns.Why then ns.Why("next", "kept the plan's step " .. planned .. ": the solve put " .. tostring(pst.st and pst.st.name or pick) .. " on another continent first") end
      return holdPlan(c, res, true)
    end
  end
  -- the work the card is on (Next.commit): a pick inside it is the solve's order there, said nowhere; one outside it
  -- must save Next.COMMIT_SAVE (you're at it) or Next.COMMIT_SAVE_HEADING (heading there) over doing that work first,
  -- else the card stays on it - whatever hold, margin, price or interrupt below would have said. Letting go for the
  -- saving is said on the card (Next.commitLeft). Heading there, a stop you are standing at (Next.PASS_NEAR: a hand-in
  -- at the NPC beside you) is still an interrupt, as below; at the work, nothing is (the ready-nearby line offers it)
  -- the work you clearly left (Next.leftWork): the card sends you back to it only for a saving, as it would leave work
  -- for one (else the solve, asked afresh, could pick the very work you walked away from)
  local LW = Next.leftWork
  if LW and pick and inLeft(LW, list[pick]) then
    -- (the plan's step, else the window's first stops of the plan, else any other stop - work behind you - that can come
    -- first: one that can't - the objective of a quest not taken yet - has no order, and with every plan stop of the
    -- window in work you left, the card went back to the left work by default)
    local cands = {}
    if byStep[planned] and not inLeft(LW, list[planned]) then cands[1] = planned end
    for pass = 1, 2 do
      for _, st in ipairs(c.stops) do
        if #cands >= Next.LEFT_TRIES then break end
        if st.st and st.id ~= planned and (pass == 1) == (st.plan ~= nil) and not inLeft(LW, st.st) then cands[#cands + 1] = st.id end
      end
    end
    local alt, k
    for _, j in ipairs(cands) do
      local was = P.first
      P.first = j
      local kj = ns.Horizon.Solve(P)
      P.first = was
      if kj.first and kj.score > -math.huge then alt, k = j, kj; break end
    end
    if alt then
      if realSecs(k) - realSecs(res) < Next.LEFT_SAVE then
        Next.vendor = nil
        local kp, kst = firstStep(k); if kst then k.first = kst end
        res, pick, pst = k, kp or alt, kst or byStep[alt]
      end
    end
  end
  local C, cst = c.C, c.cst
  local inUnit = false
  local f0 = res.first
  local f0w = f0 and f0.w
  local atStop = f0 and f0.opt and not f0.behind and f0w and f0w[3] == pinst and (f0w[1] - px) ^ 2 + (f0w[2] - py) ^ 2 <= Next.PASS_NEAR ^ 2
  -- (the town's business around you - a pick-up, a hand-in, a flight path or trainer within Next.SAME_PLACE - is no
  -- leaving the work: the hub loop takes a town's stops before heading out, and held off them the simulated player went
  -- out for one thing and came back for the rest, thin trips 92 -> 147)
  local townHere = pst and pst.w and pst.w[3] == pinst and pst.st and NPC_KIND[pst.st.k] and (pst.w[1] - px) ^ 2 + (pst.w[2] - py) ^ 2 <= Next.SAME_PLACE ^ 2
    and (walkLine(c.here and c.here[1] and { m = c.here[1], x = c.here[2], y = c.here[3], w = { px, py, pinst } } or nil, pst.st, px, py, pinst) or 0) <= Next.SAME_PLACE -- (and on foot)
  if C and (C.started or C.engaged) and cst and byStep[cst] and not (atStop and not C.engaged) and not townHere then
    -- (a pick inside it, or another step of its quest: the same work in the headline - the solve's order there is free)
    if pick and (C.set[list[pick]] or (C.lead.q and C.lead.q > 0 and list[pick].q == C.lead.q)) then
      inUnit = true
    else
      local was = P.first
      P.first = cst
      local kept = ns.Horizon.Solve(P)
      P.first = was
      if kept.first and kept.score > -math.huge then
        local gain = realSecs(kept) - realSecs(res) -- (time saved, not XP: Next's realSecs)
        if gain < (C.engaged and Next.COMMIT_SAVE or Next.COMMIT_SAVE_HEADING) then
          Next.vendor = nil
          local kp, kst = firstStep(kept); if kst then kept.first = kst end
          res, pick, pst, inUnit = kept, kp or cst, kst or byStep[cst], true
        else
          local to = list[pick or planned]
          Next.commitLeft = { at = to, from = C.lead, saves = gain, t = gclock() }
          commitWhy("left " .. nameOfStep(C.lead) .. " for " .. nameOfStep(to) .. ": it saves " .. math.floor(gain) .. " s over finishing it first")
          Next.commit = nil
        end
      end
    end
  end
  -- the quest-giver you stand at has the plan's work for you now (Next.AtGiver): it comes first, before the work the card
  -- held elsewhere, a margin, a town pick-up or a hand-in further off - the best order that starts with one of theirs
  local atGiver = false
  if Next.rules.atGiver then
    local ids, already = Next.AtGiver(c, res.first)
    if already then atGiver = true
    elseif ids and #ids > 0 then
      local was, bestK = P.first, nil
      for _, id in ipairs(ids) do
        P.first = id
        local k = ns.Horizon.Solve(P)
        if k.first and k.score > -math.huge and (not bestK or k.score > bestK.score) then bestK = k end
      end
      P.first = was
      local kp, kst = nil, nil
      local vendor0 = Next.vendor
      if bestK then Next.vendor = nil; kp, kst = firstStep(bestK) end
      if not kp then Next.vendor = vendor0 end
      if kp then
        bestK.first = kst
        if ns.Why and pick ~= kp then ns.Why("next", "step " .. kp .. " (" .. tostring(list[kp].name) .. ") first: you're at " .. tostring(list[kp].npc) .. ", who has it for you now" .. (pick and (" - not step " .. pick .. " (" .. tostring(list[pick] and list[pick].name) .. ") first") or "")) end
        res, pick, pst, inUnit, atGiver = bestK, kp, kst, false, true
      end
    end
  end
  -- the plan's next step is a trip: it stays on the card unless the pick is a prize close by (worth doing before you go)
  -- (only within Next.HOLD_NEAR of you; the prize already on the card gets 1.5x that, so it doesn't flip at the edge)
  local holdR = (last and last.pick and last.pick == pick) and Next.HOLD_NEAR * 1.5 or Next.HOLD_NEAR
  -- (a quest from behind you before the plan's trip, its work and hand-in all in its own zone (Next.WorkLocal): as far as
  -- such quests are offered at all, Next.BEHIND_YD - the plan never comes back for it, the trip out is its last
  -- chance, and its price already says it is worth the way. Held to HOLD_NEAR, a gnome warlock of 55 in Western
  -- Plaguelands was flown to Un'Goro with The Wildlife Suffers Too 802 yd away and River Ends, Argent Dawn Commission
  -- around it, all worth their XP - the solve's own pick set aside, t28-wpl-crossing. Not a delivery to another zone:
  -- Morgan Stern, picked up across Stormwind before the flight to the Badlands for a hand-in in Dustwallow Marsh, cost a
  -- level 37 2 min - pick audit, t00-rep)
  if c.onTrip and pst and pst.behind and pst.opt and pst.st and Next.WorkLocal(list, pst.st) then
    holdR = math.max(holdR, (last and last.pick and last.pick == pick) and Next.BEHIND_YD * Next.BEHIND_KEEP or Next.BEHIND_YD)
  end
  -- (by the walk where the map's walks say the line is too short: a prize over a cliff is not "close")
  local closePrize = pst and pst.w and pst.w[3] == pinst and (pst.visit or (pst.opt and (pst.w[1] - px) ^ 2 + (pst.w[2] - py) ^ 2 <= holdR ^ 2
    and (walkLine(c.here and c.here[1] and { m = c.here[1], x = c.here[2], y = c.here[3], w = { px, py, pinst } } or nil, pst.st or pst, px, py, pinst) or 0) <= holdR))
  -- (the card already on this trip, Next.commit: a prize comes first now only at its NPC, Next.PASS_NEAR)
  -- (once you have started on it - moved off from where the card showed it, Next.TripStarted. Before that the card has
  -- only shown it: a prize close by on foot is weighed as for any trip of the plan's (closePrize, below), and said. Held
  -- from the first look, the card kept a level 31 hunter's flight to Stranglethorn over Hillsbrad's Hoard 207 yd away
  -- that its own solve had picked - the solve and the card disagreeing, t10-rep-hb on the nine-zone plans)
  local tripHeld = C and C.trip and C.trip == list[planned] and Next.TripStarted(C, px, py, pinst) and pst and (pst.opt or pst.visit or pst.early or pst.behind) and not c.pf
    and not (pst.w and pst.w[3] == pinst and (pst.w[1] - px) ^ 2 + (pst.w[2] - py) ^ 2 <= Next.PASS_NEAR ^ 2)
  if tripHeld then
    if ns.Why then ns.Why("next", "kept the plan's step " .. planned .. ": the trip on the card, " .. tostring(pst.st and pst.st.name or "a stop") .. " not at hand") end
    return holdPlan(c, res)
  end
  -- a quest of yours finished, its hand-in about as near as a fresh pick-up the card would send you to (Next.READY_SLACK)
  -- and that pick-up not on the way there (Next.READY_ONWAY): the hand-in first (a gnome warlock in Mount Hyjal with
  -- Feathers in Flight and Final Death finished 640-730 yd from Sefira and Hnaz was sent 651 yd the other way to pick up
  -- Kits and Cats, t34-hyjal-handins)
  -- (not while the card is on other work, still to do: that is the card's commitment and the hysteresis below)
  local lastOn = last and last.pick and list[last.pick]
  local onWork = lastOn and not last.ready and lastOn.k ~= "accept" and last.pick ~= pick and E.Status(last.pick) == "todo"
  -- (nor when the solve's first stop is at hand: an extra at its NPC, a prize close by - an elite you said Yes to beside you)
  -- (an elite or optional quest you said Yes to, its stop at hand: Elite.lua puts it where it fits; asked only when the
  -- rule would act - the list scan is not every solve's)
  local function yesNear()
    for _, st in ipairs(c.stops) do
      local w = st.w
      if st.st and st.st.elite and w and w[3] == pinst and (w[1] - px) ^ 2 + (w[2] - py) ^ 2 <= Next.HOLD_NEAR ^ 2 then return true end
    end
    -- (or the card asking about one where you stand: Elite.Suggest - at its giver, its work or its hand-in)
    if ns.Elite and ns.Elite.Suggest then local ok, sg = pcall(ns.Elite.Suggest); if ok and sg and (sg.d or math.huge) <= Next.SAME_PLACE / 2 then return true end end
    local keep = ns.char and ns.char.eliteKeep
    if keep and next(keep) then
      for i2, s2 in ipairs(list) do
        if s2.elite and keep[s2.q] and E.Status(i2) == "todo" then
          local w = wpos(s2)
          if w and w[3] == pinst and (w[1] - px) ^ 2 + (w[2] - py) ^ 2 <= (Next.HOLD_NEAR * 2) ^ 2 then return true end
        end
      end
    end
    return false
  end
  -- (a hand-in the rule put on the card holds it by the hysteresis below only while the rule still would: at hand, a stop
  -- you said Yes to or an interrupt goes first)
  if last and last.ready and (atStop or closePrize or yesNear()) then last = nil end
  if Next.rules.readyFirst and not inUnit and not onWork and not atStop and not closePrize and not atGiver then
    local was0 = pick or planned
    local j = Next.ReadyFirst(list, was0, c)
    if j and not yesNear() then
      if not byStep[j] then c.add(j, {}) end
      if byStep[j] then
        local was = P.first
        P.first = j
        local forced = ns.Horizon.Solve(P)
        -- (heading out to that hand-in, a pick-up of this town still comes first - Next.PickupFirst, as for any pick: the
        -- rule went before that one. A tauren warrior in Mount Hyjal was sent 445 yd to hand in Trail Assist past
        -- Tribal Colors' giver 184 yd away on the way out - mutate sweep, QuestieDB 1.1.11)
        local tp = forced.first and c.roomInLog and Next.rules.pickupFirst and Next.PickupFirst(list, planned, j, px, py, pinst, c.fits)
        if tp and tp ~= j then
          if not byStep[tp] then c.add(tp, {}) end
          if byStep[tp] then
            byStep[tp].pickupFirst = true
            P.first = tp
            local f2 = ns.Horizon.Solve(P)
            if f2.first then forced = f2 else tp = nil end
          else tp = nil end
        else tp = nil end
        P.first = was
        if forced.first then
          Next.vendor = nil; local kp, kst = firstStep(forced); if kst then forced.first = kst end
          res, pick, pst = forced, kp or tp or j, kst or byStep[tp or j]
          if ns.Why then ns.Why("next", "hand-in " .. j .. " (" .. tostring(list[j].name) .. ") before the pick-up " .. tostring(was0) .. " (" .. tostring(list[was0] and list[was0].name) .. "), as far: it is finished") end
          if tp and ns.Why then ns.Why("next", "step " .. tp .. " (" .. tostring(list[tp].name) .. ") first: a pick-up here, on your way out to that hand-in") end
          Next.res = res
          last = { sig = sig, at = now, pick = pick, pickStep = pick and list[pick], res = res, planned = planned, saves = res.saves, ready = true }
          return pick
        end
      end
    end
  end
  if (c.holdPlanned or c.count == 0) and not closePrize and not c.pf and not inUnit and not atGiver then
    local opts = 0
    for _, st in ipairs(c.stops) do if st.opt then opts = opts + 1 end end
    if opts > 0 and ns.Why then ns.Why("next", "kept the plan's step " .. planned .. ": " .. opts .. " stop(s) close by weighed, none worth doing before it") end
    return holdPlan(c, res)
  end
  -- hysteresis: the step on the card stays unless the new pick beats keeping it by Next.MARGIN seconds
  -- (except an interrupt: an extra at its NPC, within Next.PASS_NEAR - said at once. A quest behind you is a choice,
  -- not an interrupt: it keeps the margin)
  local fw = res.first and res.first.w
  -- (and the work of the giver you stand at, Next.AtGiver: the same kind of interrupt, for the plan's own steps)
  local passing = atGiver or (res.first and res.first.opt and not res.first.behind and fw and fw[3] == pinst and (fw[1] - px) ^ 2 + (fw[2] - py) ^ 2 <= Next.PASS_NEAR ^ 2)
  local keep = not inUnit and not passing and last and last.pick and byStep[last.pick] and last.pick ~= pick and list[last.pick]
  -- (the card's stop and the new pick in the same place, Next.SAME_PLACE: the card stays on its stop until it is done)
  local samePlace = false
  if keep then
    local kw, nw = byStep[last.pick].w, fw
    samePlace = kw and nw and kw[3] == nw[3] and (kw[1] - nw[1]) ^ 2 + (kw[2] - nw[2]) ^ 2 <= Next.SAME_PLACE ^ 2
    -- (and on foot: the two sides of a cliff are no one place - Travel.WalkYd, as yards of line)
    if samePlace and ns.Travel and ns.Travel.WalkYd then
      local ks, ns2 = byStep[last.pick], res.first
      local wy = ks and ns2 and ks.m and ns2.m and ks.m == ns2.m and ns.Travel.WalkYd(ks, ns2)
      if wy and wy / OFFNET > Next.SAME_PLACE then samePlace = false end
    end
  end
  if keep then
    P.first = last.pick
    local kept = ns.Horizon.Solve(P)
    if kept.first and (samePlace or res.score - kept.score < Next.MARGIN) then Next.vendor = nil; local kp, kst = firstStep(kept); if kst then kept.first = kst end; res, pick = kept, kp or last.pick end
  end
  -- before you head out, the quests this town gives you (Next.PickupFirst): their work can be done on the same trip out.
  -- from: the step the card would show -> true when that pick-up is the pick now
  -- (a slot for it: one the window leaves, or - when the card heads out to a hand-in - the one that hand-in frees on the
  -- way: the window's own pick-ups come after it. The forced solve below checks an order fits the log. At 39/40 the
  -- window's far pick-up held the last slot and the card walked past The Stolen Journal's giver to Grund and Gozwin's
  -- hand-in - mutate --play 7, m7-gnome_warlock-1074, HEADS-OUT)
  local function pickupFirst(from)
    local fs = from and byStep[from]
    local fits = (fs and (fs.load or 0) < 0) and Next.FitsAny or c.fits
    local j = c.roomInLog and Next.rules.pickupFirst and Next.PickupFirst(list, planned, from, px, py, pinst, fits)
    if not j then return false end
    if not byStep[j] then c.add(j, {}) end
    local stop = byStep[j]
    if not stop then return false end
    stop.pickupFirst = true
    local was = P.first
    P.first = j
    local forced = ns.Horizon.Solve(P)
    P.first = was
    if not forced.first then return false end
    Next.vendor = nil; local kp, kst = firstStep(forced); if kst then forced.first = kst end; res, pick = forced, kp or j
    return true
  end
  -- (not off the work you're at; heading out to it, a pick-up of this town still comes first)
  local pf = not (inUnit and C and C.engaged) and not atGiver and pickupFirst(pick)
  -- what the pick saves over doing the plan's step first: the window solved with that step first, against this one
  -- (the card shows it: "saves ~3 min"). Once per pick: the same pick against the same plan step keeps its figure
  local function savings()
    if not (pick and pick ~= planned and byStep[planned]) then return end
    if last and last.pick == pick and last.planned == planned and last.saves ~= nil then res.saves = last.saves; return end
    local was = P.first
    P.first = planned
    local alt = ns.Horizon.Solve(P)
    P.first = was
    res.saves = (alt.first and alt.score > -math.huge) and math.max(0, res.score - alt.score) or false
  end
  savings()
  -- the confusion price (Next.CONFUSION; 0 = off): leaving the plan's step must save more than it costs a person to follow
  -- - more the further it sends you from what you'd expect, more again when the card can't name what it pays
  -- (docs/research/route-feel.md). Not for an interrupt at its NPC (passing), nor when the plan's step can't come first
  -- (a pick already on the card has paid its price: priced again as you walk, it would flip on and off).
  -- Nor for a pick-up of this town before you head out (Next.PickupFirst): that rule is about what a player feels left
  -- behind (walked past, or come back for), not time - the price kept the plan's step and sent you out past it. And
  -- when the price does keep the plan's step, which heads out, that step asks for its town pick-up first too (a pick
  -- that was itself a pick-up asked for none)
  -- (nor when the pick is the finished hand-in the readyFirst rule puts before the plan's fresh pick-up, Next.ReadyFirst:
  -- the price kept Kits and Cats 651 yd off over Final Death 640 yd off once the plan's step was that pick-up - t34)
  local function readyOverPickup()
    return Next.rules.readyFirst and list[planned].k == "accept" and list[pick] ~= nil and list[pick].k == "turnin" and Next.ReadyFirst(list, planned, c) == pick
  end
  if not pf and not inUnit and Next.CONFUSION > 0 and pick and pick ~= planned and byStep[planned] and not passing and type(res.saves) == "number"
    and not (last and last.pickStep and last.pickStep == list[pick]) and not readyOverPickup() then
    local price, why = Next.ConfusionPrice(pick, c)
    if price > 0 and res.saves < price then
      if ns.Why then ns.Why("next", string.format("kept the plan's step %d: %s saves %.0f s, under its confusion price %.0f s (%s)", planned, tostring(list[pick] and list[pick].name or pick), res.saves, price, why)) end
      Next.confused = (Next.confused or 0) + 1
      if pickupFirst(planned) then savings()
      else
        return holdPlan(c, res, true)
      end
    end
  end
  Next.res = res
  last = { sig = sig, at = now, pick = pick, pickStep = pick and list[pick], res = res, planned = planned, saves = res.saves }
  if pick and pick ~= planned and ns.Why then
    local s = list[pick]
    ns.Why("next", "step " .. pick .. " (" .. tostring(s.name or s.k) .. ") before the plan's step " .. planned .. ": " .. Next.Reason(pick))
  end
  -- a quest the plan passed as behind you, picked up again here: it's on your route now (Engine.BehindYou) - however it
  -- came into the stops (also via the window, where it is todo only because it was taken)
  local ps = pick and list[pick]
  Next.taken = ps and ((byStep[pick] and byStep[pick].behind) or (E.BehindYou and E.BehindYou(ps, true))) and ps or nil
  return pick
end

-- Before leaving a hub, look past window boundaries (including a locked chain
-- or flight). Recheck after every action so a hand-in can open a follow-up.
Next.HUB_RADIUS = 85
Next.HUB_LOOK = 60

Next.OBJECTIVE_RADIUS = 40 -- short walk to another active quest at this camp

function Next.HubStop(c, target)
  local list, E, St, here = c.list, c.E, c.St, c.here
  local dest, C = list[target], c.C
  if not ((Next.rules.hub or Next.rules.objectives) and here[1] and here[2] and here[3] and dest) then return end
  -- A previous trip can still be on the card just after landing.
  if C and ((C.trip == dest and Next.TripStarted(C, c.px, c.py, c.pinst))
    or (C.set and C.set[dest] and (C.started or C.engaged))) then return end
  local me = {m=here[1], x=here[2], y=here[3], w={c.px,c.py,c.pinst}}
  local distance = math.huge
  if not isTrip(dest) then
    if not Next.KIND[dest.k] or not dest.m or dest.unknown then return end
    if dest.m == me.m then distance = walkLine(me, dest, c.px, c.py, c.pinst) or 0 end
  end
  local hub = Next.rules.hub and distance > 2 * Next.HUB_RADIUS
  local field = Next.rules.objectives and distance > 2 * Next.OBJECTIVE_RADIUS
  if not (hub or field) then return end
  -- Finish NPC conversations first, then the closest live objective.
  local best, cost, objective, nearest
  for j = math.max(1,c.planned-Next.HUB_LOOK), math.min(#list,c.planned+Next.HUB_LOOK) do
    local s = list[j]
    if j % 20 == 0 then ns.MaybeYield() end
    local hand, work = s.k == "turnin", s.k == "obj"
    local pickup = hub and s.k == "accept" and j >= c.planned and c.roomInLog and c.fits(j)
    local radius = work and Next.OBJECTIVE_RADIUS or Next.HUB_RADIUS
    if j ~= target and s.m == me.m and s.q and s.q > 0 and not s.unknown
      and ((field and work and not best) or (hub and hand) or pickup)
      and not s.inserted and not s.added then
      local w = wpos(s)
      if w and w[3] == c.pinst and (w[1]-c.px)^2 + (w[2]-c.py)^2 <= radius^2
        and not isDismissed(j,c.px,c.py,c.pinst) and not giverOff(s)
        and E.Status(j) == "todo" and E.Available(j)
        and (not hand or St.QuestReady(s.q)) then
        local d = walkLine(me,s,c.px,c.py,c.pinst)
        if d and d <= radius then
          if work then
            if (not nearest or d < nearest) and E.CanBatchObjective(j) then objective, nearest = j, d end
          else
            local score = d + (hand and 0 or Next.PASS_NEAR)
            if not cost or score < cost then best, cost = j, score end
          end
        end
      end
    end
  end
  return best or objective
end

local function beforeDeparture(c, pick)
  local j = Next.HubStop(c, pick or c.planned)
  if not j then return pick end
  local st = c.byStep[j] or c.add(j, {opt=true})
  if not st or st.behind then return pick end
  local P = c.P
  local was = P.first
  P.first = j
  local forced = ns.Horizon.Solve(P)
  P.first = was
  if not forced.first or forced.first.step ~= j or forced.score == -math.huge then return pick end
  if st.st.k == "obj" then st.field = true else st.hub = true end
  Next.vendor, Next.taken, Next.res = nil, nil, forced
  last = {sig=c.sig, at=c.now, pick=j, pickStep=c.list[j], res=forced, planned=c.planned}
  if ns.Why then ns.Why("next", "step "..j.." before leaving this area for step "..(pick or c.planned)) end
  return j
end

local function pick(planned)
  local E, St = ns.Engine, ns.State
  local list = BeelineData and BeelineData.steps
  if not (Next.Enabled() and planned and list and list[planned] and ns.Horizon) then Next.res = nil; return nil end
  local d = BeelineData
  if d.dungeon or d.special then Next.res = nil; return nil end
  -- on the way somewhere (the plan's next step is the trip: Fly to Wetlands), the trip is the step - the card says where
  -- you're going - unless something close by is worth doing first (a quest still worth XP right here, a hand-in in
  -- this town): the solve runs over the stops past the trip and those, and only such a prize takes the card
  local onTrip = isTrip(list[planned])
  -- Use one position for map and world distances. The arrow's last sample can
  -- still be on the previous continent just after a teleport or loading screen.
  local here = ns.State.Position and { ns.State.Position() } or {}
  local px, py, pinst
  if here[1] and here[2] and here[3] then px, py, pinst = HBD:GetWorldCoordinatesFromZone(here[2], here[3], here[1]) end
  if not px then px, py, pinst = HBD:GetPlayerWorldPosition() end
  if not px then return nil end
  local load = (St.LogCount and St.LogCount()) or 0
  local cap = (St.MaxLog and St.MaxLog()) or 25
  local bags = ns.Errands and ns.Errands.FreeSlots and ns.Errands.FreeSlots() or -1
  -- (your level too: a level-up wakes the pick-ups that waited for it)
  local sig = table.concat({ planned, #list, list._gen or 0, priceSig(), here[1] or 0, load, cap,
    math.floor(px / 15), math.floor(py / 15), pinst or 0, tostring(d), math.min(bags, 7) }, ":")
  local now = GetTime and GetTime() or 0
  if held then restoreHeld(list) end -- (the card as it was before a /reload: Next.LoadHeld)
  -- the pick on the card, by the step table: a stop inserted before it shifts its index
  if last and last.pickStep then
    local j = last.pick
    if not (j and list[j] == last.pickStep) then j = nil; for k = 1, #list do if list[k] == last.pickStep then j = k; break end end end
    last.pick = j
  end
  if last and last.sig == sig and now - last.at < Next.RESOLVE and last.pick and list[last.pick] and E.Status(last.pick) == "todo" then return last.pick end
  -- (dead or a ghost: no solve from where your ghost is - a zone crossed on the run back re-plans too - the card keeps
  -- its pick until you're alive; see Engine.UpdateFocus)
  if ns.Is(UnitIsDeadOrGhost, "player") and last and last.pick and list[last.pick] and E.Status(last.pick) == "todo" then return last.pick end

  -- (a "not now" ends when you move on: checked every solve, not only when that stop is a candidate again)
  for key in pairs(Next.dismissed) do holds(key, here[1], pinst) end
  local c = { E = E, St = St, list = list, planned = planned, px = px, py = py, pinst = pinst, here = here, load = load, cap = cap,
    roomInLog = load < cap, -- (a full log: no pick-up is a candidate at all)
    sig = sig, now = now, onTrip = onTrip,
    holdPlanned = onTrip, -- (the plan's step stays on the card unless a prize close by comes first)
    holdAt = onTrip and planned or nil } -- (the step that stays: the trip, or a grind / note the window stopped at)
  candidates(c)
  c.C = commitLive(c) -- (the work the card is on: Next.commit)
  -- (the work you left: forgotten once you are back near it, or after a while)
  local function live(LW)
    if not LW then return nil end
    LW.prev = live(LW.prev)
    -- (and work left on another list - another route, a rebuilt plan: its steps are not this one's)
    if LW.list ~= list or now - LW.t > Next.LEFT_SECS or (LW.w and LW.w[3] == pinst and (LW.w[1] - px) ^ 2 + (LW.w[2] - py) ^ 2 <= (LW.spread + Next.COMMIT_ENGAGE) ^ 2) then return LW.prev end
    return LW
  end
  Next.leftWork = live(Next.leftWork)
  gatherWindow(c)
  gatherExtras(c)
  commitStops(c)
  setNeeds(c.stops, list)
  trimStops(c)
  if not solveStops(c) then Next.res = nil; return keepPlanned(c) end
  local r = choosePick(c)
  -- (the plan's step left standing - kept over a pick on another continent, under the confusion price, the plan's own
  -- way best - while it is a stop the route only took in, far from you: the plan's next own step instead. Held as the
  -- plan's step, the added stop took the card ahead of the plan's own work: a quest in your log added at login in
  -- Redridge, 2.4k yd off, over Stormwind's Missing Diplomat; one in Loch Modan after you flew to Stormwind; a hand-in
  -- in Loch Modan over the Wetlands work around you - mutate sweep, QuestieDB 1.1.11)
  if r == nil and Next.AddedFar(c) then r = holdPlan(c, c.res) end
  -- (and the solve's pick that very stop: it pays the confusion price any pick pays to leave the plan's way, against the
  -- plan's next own step - the plan's step only by where the route put it in. Off the plan's way its order counted for
  -- nothing, and a hand-in added in Westfall at login, 2.3k yd from Stormwind, took the card over the plan's Duskwood
  -- work by under a minute once the pick-up before it was behind you - mutate sweep, QuestieDB 1.1.11)
  if r ~= nil and r == planned and Next.CONFUSION > 0 and Next.AddedFar(c) and c.P and Next.res then
    local n = c.holdAt
    if not n then for j = planned + 1, math.min(#list, planned + Next.SCAN) do if not list[j].inserted and E.Status(j) == "todo" then n = j; break end end end
    if n and not c.byStep[n] then c.add(n, {}) end
    if n and c.byStep[n] then
      local P, was = c.P, c.P.first
      P.first = n
      local forced = ns.Horizon.Solve(P)
      P.first = was
      local saves = forced.first and forced.score > -math.huge and (Next.res.score - forced.score) or nil
      local price, why = Next.ConfusionPrice(planned, setmetatable({ planned = n }, { __index = c }))
      if saves and saves < price then
        if ns.Why then ns.Why("next", string.format("the plan's step %d (%s) was only added, far from you: it saves %.0f s over the plan's step %d, under its confusion price %.0f s (%s)", planned, tostring(list[planned].name or list[planned].k), saves, n, price, why)) end
        r = holdPlan(c, Next.res)
      end
    end
  end
  return beforeDeparture(c, r)
end
-- is the plan's step a stop the route only took in (Engine.InsertStop), farther from you than Next.ADDED_HOLD (or on
-- another continent), and off the plan's way - not on the map the plan's next own step goes to? (Near, it stands as the
-- plan's step: a hand-in added in Ironforge while the solve wants Feralas. On the plan's way: a flight path added where
-- the plan's trip lands - the plan goes there anyway)
function Next.AddedFar(c)
  local list, planned = c.list, c.planned
  local s = list[planned]
  if not (s and s.inserted) then return false end
  local w = wpos(s)
  if not w then return false end
  if w[3] == c.pinst and (w[1] - c.px) ^ 2 + (w[2] - c.py) ^ 2 <= Next.ADDED_HOLD ^ 2 then return false end
  local E = c.E or ns.Engine
  for j = planned + 1, math.min(#list, planned + Next.SCAN) do
    local t = list[j]
    if not t.inserted and E.Status(j) == "todo" then
      local m = t.m or (isTrip(t) and t.to) or nil
      if m then return m ~= s.m end
    end
  end
  return true
end

-- a solve: what its prices depend on is taken once, and the trip-planner searches they may start are bounded
-- (Next.ASK_PER_PICK) - whatever way it ends
function Next.Pick(planned)
  Next.Cancel() -- (a solve running in the background is for a state this one replaces)
  sigNow, askLeft = nil, nil
  sigNow, askLeft = priceSig(), Next.ASK_PER_PICK
  -- (inside a route job: no pcall - a pause can't cross one. Outside a refresh, the statuses kept for the solve, as
  -- inside one: Engine.ReadPass)
  local ok, r
  ns.Engine.ReadPass(function() ok, r = ns.Call(pick, planned) end)
  sigNow, askLeft = nil, nil
  if not ok then error(r, 0) end
  return r
end

-- The same solve spread over frames: at most Next.BUDGET_MS of each frame (ns.MaybeYield pauses it inside the search
-- and the trip planner), done(pick) when it ends - nil when it failed (logged). Walking re-solves this way (perf: a
-- whole solve is 20-40 ms). A newer request, or a solve run at once (Next.Pick), cancels the one running.
Next.BUDGET_MS = 1
local pendingDone -- (a finished solve's pick, for the next frame; a newer solve drops it)
-- (the solve is a job of ns.Jobs, kind "solve": its price signature and its bound on trip searches are its own, swapped
-- in for each slice and out after it)
function Next.Busy() return ns.Jobs.Busy("solve") end
function Next.Cancel() pendingDone = nil; ns.Jobs.Cancel("solve") end
local function enter(j) sigNow, askLeft = j.sig, j.ask; ns.Engine.SolveEnter(j) end
local function leave(j) j.ask = askLeft; sigNow, askLeft = nil, nil; ns.Engine.SolveLeave(j) end
Next._driver = ns.Jobs._driver -- (the perf battery ticks it)
function Next._Reset() sigNow, askLeft = nil, nil end -- (a route job dropped inside a solve: Engine.Post)
function Next.PickAsync(planned, done)
  -- (while a route change's passes run, no background solve: it would be for a state they are changing - their own
  -- refreshes solve, and one more runs when they end)
  if ns.Engine and ns.Engine.Busy and ns.Engine.Busy() then ns.Engine.Due(); return end
  Next.Cancel()
  sigNow, askLeft = nil, nil
  -- (and the trip to its pick, worked out here too, sliced like the rest: planning it in the card's frame costs 8-10 ms)
  local j = ns.Jobs.Post("solve", function(p)
    local r = pick(p)
    local L = BeelineData and BeelineData.steps
    local st = L and L[r or p]
    if st and ns.Engine and ns.Engine.TravelFor then ns.Call(ns.Engine.TravelFor, st) end
    return r
  end, { arg = planned, budget = Next.BUDGET_MS, enter = enter, leave = leave, logAs = "next", timeAs = "solve slice",
    fail = function() done(nil) end,
    -- (its pick goes on the card in the next frame: the card and the arrow's trip are a frame's work of their own)
    done = function(r)
      local mine = function() done(r) end
      pendingDone = mine
      if C_Timer and C_Timer.After then C_Timer.After(0, function() if pendingDone == mine then pendingDone = nil; local t0 = debugprofilestop(); mine(); if ns.Time then ns.Time("pick on card", debugprofilestop() - t0) end end end) end
    end })
  j.sig, j.ask = priceSig(), Next.ASK_PER_PICK
end
-- (tests: run the one in the background to its end now)
function Next.Settle() ns.Jobs.Settle("solve"); local f = pendingDone; pendingDone = nil; if f then f() end end

-- the last solve's pick, by the step itself, while it is still to do (the card keeps it while the next solve runs)
function Next.LastPick()
  local list = BeelineData and BeelineData.steps
  if not (last and last.pickStep and list) then return nil end
  local j = last.pick
  if not (j and list[j] == last.pickStep) then j = nil; for k = 1, #list do if list[k] == last.pickStep then j = k; break end end end
  if j and ns.Engine.Status(j) == "todo" then return j end
end

-- the last solve's stop for step i (nil: not in it)
local function seqStop(i)
  local seq = Next.res and Next.res.seq
  if not seq then return nil end
  for n = 1, #seq do local s = seq[n]; if s.step == i then return s end end
end
-- why the solve took stop st out of plan order: "here"/"nearby" (behind you), "rejoin" (a block near you before the
-- plan's step: Next.rejoin), "pickupFirst", "chain", "visit", "early", "opt", "way". skipRejoin: the kind below it
local function kindOf(st, skipRejoin)
  if st.field then return "field" end
  if st.hub then return "hub" end
  if st.behind then
    -- "nearby" only within twice HOLD_NEAR: across the zone it is "in this zone" (a report: Gizzix Grimegurgle, 1.6k yd
    -- off on the far side of Dustwallow, was "nearby")
    local ep = ns.Engine and ns.Engine.pos
    local d2 = ep and st.w and st.w[3] == ep[3] and (st.w[1] - ep[1]) ^ 2 + (st.w[2] - ep[2]) ^ 2
    if d2 and d2 <= Next.HOLD_NEAR ^ 2 then return "here" end
    if d2 and d2 <= (2 * Next.HOLD_NEAR) ^ 2 then return "nearby" end
    -- "in this zone" only when you are in its zone: riding in from Shen'dralas, a Feralas quest read "in this zone"
    local s = st.step and BeelineData and BeelineData.steps and BeelineData.steps[st.step]
    local m = ns.State and ns.State.Position and ns.State.Position()
    return (s and m and s.m == m) and "zone" or "way"
  end
  local rj = Next.rejoin
  if not skipRejoin and rj and st.step and st.step >= rj.at then return "rejoin" end
  if st.pickupFirst then return "pickupFirst" end
  if st.early then return st.chain and "chain" or st.visit and "visit" or "early" end
  -- (another of the giver you stand at: Horizon.SAME_GIVER)
  if st.sameGiver or (not st.opt and st.giver and Next.lastP and Next.lastP.giver == st.giver) then return "giver" end
  if st.opt then return "opt" end
  return "way"
end
local REASON = {
  field = "finish the nearby objective before leaving this area",
  hub = "finish nearby hand-ins and pick-ups before heading out",
  here = "right here and still worth XP at your level (the plan has it earlier)",
  nearby = "nearby and still worth XP at your level (the plan has it earlier)",
  zone = "in this zone and still worth XP at your level (the plan has it earlier): done before you leave",
  pickupFirst = "pick it up before you head out - its work can be done on the same trip",
  chain = "the chain goes on right here - hand it in and take the next",
  visit = "the plan comes back here for this later - done now, that trip back goes",
  early = "while you're here - it saves coming back for it later",
  opt = "a quest you picked up on the way, handed in where it costs least",
  way = "on the way - the whole route from here is shorter this way",
  giver = "the quest-giver you're at has this one too - before you walk to the next",
}
local TAG = { field = "nearby objective", hub = "before heading out", here = "right here", nearby = "nearby", zone = "in this zone", pickupFirst = "before you head out", chain = "chain continues",
  visit = "saves a trip back", early = "while you're here", opt = "on the way", way = "on the way", giver = "same quest-giver" }

-- why a step picked out of plan order, in words
function Next.Reason(i)
  local st = seqStop(i)
  if not st then return "" end
  local kind = kindOf(st)
  if kind == "rejoin" then
    local rj, L = Next.rejoin, BeelineData and BeelineData.steps
    if rj.wait and L and L[rj.wait] then
      local t = L[rj.wait]
      return "the plan's next step, " .. (t.name or t.text or "its next step") .. ", is across the zone; these later ones are right around you, so they come first"
    end
    if rj.trip and L and L[rj.trip] then
      local t = L[rj.trip]
      return "the plan's next step is a trip to " .. (t.dest or t.text or "another zone") .. ", then it quests here; these come first, the trip waits"
    end
    kind = kindOf(st, true)
  end
  return REASON[kind]
end

-- the card's short tag for a step picked out of plan order, and what it saves: "while you're here - saves ~3 min"
-- (the whole reason is its tooltip: Next.Reason)
function Next.Tag(i)
  local st = seqStop(i)
  if not st then return nil end
  local res = Next.res
  local kind = kindOf(st)
  local tag
  if kind == "rejoin" then tag = Next.rejoin.trip and "before the trip" or "close by first" else tag = TAG[kind] end
  -- a quest behind you saves no time, it adds XP (the score counts XP as time): show what it pays, else what it saves
  if st.behind then
    local s = BeelineData and BeelineData.steps and BeelineData.steps[i]
    local L = (UnitLevel and UnitLevel("player")) or 1
    local xp = s and s.q and ns.QuestXp and ns.QuestXp(s.q, L)
    if not xp and s and tonumber(s.level) and ns.Engine and ns.Engine.QuestXP then xp = ns.Engine.QuestXP(tonumber(s.level), L) end
    if xp and xp >= 100 then tag = tag .. " - +" .. (xp >= 1000 and string.format("%.1fk", xp / 1000) or tostring(math.floor(xp))) .. " XP" end
    return tag
  end
  local saves = res.saves
  local min = saves and math.floor(saves / 60 + 0.5) or 0
  -- (no minutes at level 60, clearing your log: "at 60 you're bored")
  if res.first and res.first.step == i and min >= 1 and not (ns.Engine and ns.Engine.finishNow) then tag = tag .. " - saves ~" .. min .. " min" end
  return tag
end

-- The facts behind the card's step when it is not the plan's own (UI/Explain.lua Explain.Ground turns them into the
-- card's one line and the "?"): why it comes first, what it connects to later and what it saves. Read only - it decides
-- nothing. -> nil when step i is the plan's step, else
--   { k = the reason's kind (Next.Reason's: here, nearby, zone, pickupFirst, chain, visit, early, opt, way; rejoin-trip,
--         rejoin-near; waits: the plan's step can't be done yet; insert: a stop added to the route; focus: one you're on),
--     at = step i, plan = the plan's step, later = the level the plan does step i at (its own place in the plan),
--     ahead = plan steps between, saves = seconds (Next.res.saves), pickSecs / planSecs = the window both ways when no
--     prize is in it, behind = a quest behind you, xp, away = its map is not yours, trip = seconds to get there,
--     work = seconds of its work left, why / lv (waits: Engine.NotYet's reason and level), dest (rejoin: the trip) }
local groundMemo = setmetatable({}, { __mode = "k" })
function Next.Ground(i)
  local E = ns.Engine
  local list = BeelineData and BeelineData.steps
  local planned = E and E.planned
  local s = list and i and list[i]
  if not (s and planned and i ~= planned and list[planned]) then return nil end
  local g = { at = i, plan = planned, later = tonumber(s.lvl), ahead = (i > planned) and (i - planned) or nil }
  local st = seqStop(i)
  if s.inserted then g.k = "insert"
  elseif E.focus == i and not st then g.k = "focus"
  elseif st then
    g.k = kindOf(st)
    if g.k == "rejoin" then
      local rj = Next.rejoin
      local t = rj and ((rj.trip and list[rj.trip]) or (rj.wait and list[rj.wait]))
      g.k = (rj and rj.trip) and "rejoin-trip" or "rejoin-near"
      g.dest = t and (t.dest or t.text or t.name) or nil
    end
    g.behind = st.behind and true or nil
  elseif list[planned].inserted then
    -- the plan's step is a stop added to the route (a quest the plan can't hold, a hand-in on the way) that the card
    -- passes for now: the card is on the plan's own next step
    g.k = "extra"
  else
    -- the plan's step can't be done now (a level it opens at, an earlier quest, room in the log): the card is on the
    -- next one it can do
    local why, lv
    if E.NotYet then local w, _, l = E.NotYet(planned); why, lv = w, l end -- (all three: an "and" would keep only the first)
    if why then g.k, g.why, g.lv = "waits", why, lv end
  end
  if not g.k then return nil end
  local res = Next.res
  if res and res.first and res.first.step == i and type(res.saves) == "number" then
    g.saves = res.saves
    -- (the window both ways, in seconds, when nothing in it is a prize: then its score is minus its time)
    local prize = false
    for _, x in ipairs(res.seq or {}) do if (x.prize or 0) > 0 then prize = true; break end end
    if not prize and res.score and res.score < 0 then g.pickSecs, g.planSecs = -res.score, -res.score + res.saves end
  end
  if g.behind or g.k == "here" or g.k == "nearby" or g.k == "zone" then
    local L = (UnitLevel and UnitLevel("player")) or 1
    g.xp = (s.q and ns.QuestXp and ns.QuestXp(s.q, L)) or ((tonumber(s.level) and E.QuestXP) and E.QuestXP(tonumber(s.level), L)) or nil
    local work = 0
    for k = 1, #list do local t = list[k]; if t.q == s.q and E.Status(k) == "todo" then work = work + 60 + ((t.k == "obj" and tonumber(t.work)) or 0) end end
    g.work = work
    -- on another map than yours: the trip there, by the trip planner (remembered for the step and your map)
    local pm, px, py = ns.State.Position()
    if pm and s.m and s.m ~= pm then
      g.away = true
      local key = pm .. ":" .. ns.State.taxiGen
      local m = groundMemo[s]
      if not (m and m.key == key) then
        local ok, _, secs = pcall(ns.Travel.Plan, { m = pm, x = px, y = py }, { m = s.m, x = s.x, y = s.y })
        m = { key = key, secs = ok and tonumber(secs) or nil }
        groundMemo[s] = m
      end
      g.trip = m.secs
    end
  end
  return g
end

-- The confusion price of putting step i on the card in place of the plan's step (seconds; Next.CONFUSION scales it, 0 =
-- off). A person expects the plan's step (for a trip, the next leg's first stop) or something right around them; the
-- price is the walk from the nearer of those to the pick (less PASS_NEAR: at its NPC it is free), CONFUSION_AWAY on
-- another map than both, at most CONFUSION_CAP - times CONFUSION_GENERIC when the reason the card can give names no
-- payoff ("on the way - the whole route from here is shorter"). -> price, a few words on why
Next.CONFUSION = 1
Next.CONFUSION_WAY_YD = 40 -- yards: a pick this close to the straight way from you to the plan's target, and on foot, is on the way: no price
Next.CONFUSION_AWAY = 300
Next.CONFUSION_CAP = 300
Next.CONFUSION_GENERIC = 2
Next.CONFUSION_EXPLAINED = 1 -- (x this for a pick that names its payoff: 0 prices only the unexplained ones)
local GENERIC_KIND = { way = true }
function Next.ConfusionPrice(i, c)
  local list, planned = c.list, c.planned
  local st, s = c.byStep[i], list[i]
  local sw = (st and st.w) or wpos(s)
  if not sw then return 0, "no place" end
  local pw, pm, tgt
  for j = planned, math.min(#list, planned + 30) do
    local t = list[j]
    if t.k ~= "fly" and t.k ~= "hearth" and wpos(t) and ns.Engine.Status(j) ~= "done" then pw, pm, tgt = wpos(t), t.m, t; break end
  end
  -- by the walk where the map's walks say the line is too short (Travel.WalkYd), as yards of line
  local W = ns.Travel and ns.Travel.WalkYd
  local O = (ns.Travel and ns.Travel.OFFNET) or 1.25
  local hm = c.here and c.here[1]
  local me = hm and c.pinst == sw[3] and { m = hm, x = c.here[2], y = c.here[3], w = { c.px, c.py, c.pinst } } or nil
  local ps = { m = s.m, x = s.x, y = s.y, w = sw }
  local pt = pw and tgt and { m = pm, x = tgt.x, y = tgt.y, w = pw } or nil
  local function walk(p, q)
    local line = math.sqrt((p.w[1] - q.w[1]) ^ 2 + (p.w[2] - q.w[2]) ^ 2)
    local v = W and p.m and q.m and p.m == q.m and W(p, q)
    return v and math.max(line, v / O) or line
  end
  -- (on the way in the literal sense - within CONFUSION_WAY_YD of the straight way from you to the plan's target, and
  -- on foot too: it adds at most twice that to the walk there - no price. Kept off the card, such a stop was walked past
  -- and come back for: card walk-pasts 31 -> 37 at scale 1. Until 3.13 the line alone: round a cliff, over it)
  if pt and c.pinst == pw[3] and pw[3] == sw[3] and ns.Travel and ns.Travel.SegDist and ns.Travel.SegDist(sw[1], sw[2], { c.px, c.py, c.pinst }, pw) <= Next.CONFUSION_WAY_YD
    and not (me and pm == hm and s.m == hm and walk(me, ps) + walk(ps, pt) - walk(me, pt) > 2 * Next.CONFUSION_WAY_YD) then return 0, "on the straight way" end
  local d = math.huge
  if pt and pw[3] == sw[3] and pm == s.m then d = walk(pt, ps) end
  if me and (not hm or hm == s.m) then d = math.min(d, walk(me, ps)) end
  local secs, jump
  if d == math.huge then secs, jump = Next.CONFUSION_AWAY, "another zone"
  else
    local sp = (ns.Travel and ns.Travel.Speed and ns.Travel.Speed()) or 7
    secs, jump = math.max(0, d - Next.PASS_NEAR) * ((ns.Travel and ns.Travel.OFFNET) or 1.25) / sp, string.format("%.0f yd off", d)
  end
  secs = math.min(secs, Next.CONFUSION_CAP)
  -- (off the plan's way - come in at another spot, Next.OffWay: no person expects to be sent round a mountain to the
  -- plan's step before the work at their feet. The price fades as the solve's plan-order cost does, Horizon.STABLE_FAR
  -- to STABLE_GONE: from the Winterspring crossing into Mount Hyjal, the summit's flight path 2,900 yd up the road and
  -- the foothills' work 1,300 yd off - the foothills first, 3.4.0 report)
  local off = c.offWay
  if off and ns.Horizon then
    local far, gone = ns.Horizon.STABLE_FAR, ns.Horizon.STABLE_GONE
    if off >= gone then return 0, string.format("you are %.0f s off the plan's way", off) end
    if off > far then secs = secs * (gone - off) / (gone - far) end
  end
  local kind = st and kindOf(st) or "way"
  local generic = GENERIC_KIND[kind] and true or false
  return Next.CONFUSION * secs * (generic and Next.CONFUSION_GENERIC or Next.CONFUSION_EXPLAINED), jump .. (generic and ", no payoff to name" or "")
end

-- can the card's step be put off ("not now")? Only a stop the solver took in from where you are - a hand-in while
-- you're here, a quest right behind you, one you picked up on the way - never the plan's own next step. Except a quest
-- in your log with no progress from a visit of the plan you are past (Engine.NoProgress, Engine.PastVisit: one picked
-- up by accident): that one you can put off even as the plan's step, and the card moves on (Engine.Compute)
function Next.CanDismiss(i)
  for _, s in ipairs((Next.res and Next.res.seq) or {}) do if s.step == i and (s.opt or s.behind) then return true end end
  local list = BeelineData and BeelineData.steps
  local s = list and list[i]
  local E = ns.Engine
  if s and s.q and s.q > 0 and (s.k == "obj" or s.k == "turnin") and E and E.NoProgress and E.NoProgress(s.q) and E.PastVisit(list, i) then return true end
  return false
end
-- a quest the plan has earlier, taken up again because it is still worth XP here (the solve's "behind" stop): the card
-- says it is a side quest first - nil when step i is not one
function Next.IsBehind(i)
  local st = seqStop(i)
  return (st and st.behind) and true or false
end
-- "not now": the stop's quest leaves the card for DISMISS_SECS (or until the zone, your level or the quest changes), and
-- the plan's order stands
function Next.Dismiss(i)
  if not Next.CanDismiss(i) then return false end
  -- (where you are: the position the once-a-second check measured, as the solve uses it)
  local ep = ns.Engine and ns.Engine.pos
  local px, py, pinst
  if ep then px, py, pinst = ep[1], ep[2], ep[3] else px, py, pinst = HBD:GetPlayerWorldPosition() end
  if not px then return false end
  local list = BeelineData and BeelineData.steps
  local key = keyOf(list, i)
  if not key then return false end
  local s = list[i]
  Next.dismissed[key] = { t = clock(), g = gclock(), m = hereMap(), inst = pinst, lvl = (UnitLevel and UnitLevel("player")) or 0, prog = (s.q and s.q > 0) and progOf(s.q) or nil }
  if ns.char then ns.char.notNow = Next.dismissed end -- (kept per character: a /reload keeps it)
  last = nil
  if ns.Engine and ns.Engine.focus == i then ns.Engine.focus, ns.Engine.focusWhy = nil, nil end
  if ns.Engine and ns.Engine.Refresh then ns.Engine.Refresh() end
  return true
end

-- the finished quests left for later (the card's "later" line): their names
function Next.Deferred()
  local out = {}
  for _, s in ipairs((Next.res and Next.res.skipped) or {}) do
    local st = BeelineData and BeelineData.steps and BeelineData.steps[s.step]
    if st and st.k == "turnin" and st.name then out[#out + 1] = st.name end
  end
  return out
end

-- the hand-in run at a hub: the finished quests you can hand in where this step is (Next.HUB_YD) - how many, and about
-- how much XP. The card names it when there are 3 or more.
-- -> { n, xp } or nil
function Next.Batch(i)
  local list = BeelineData and BeelineData.steps
  local s = list and list[i]
  local w = s and wpos(s)
  if not (w and s.k == "turnin") then return nil end
  local E, St = ns.Engine, ns.State
  local L = (UnitLevel and UnitLevel("player")) or 1
  local n, xp, seen = 0, 0, {}
  for _, j in ipairs(stepsOfKind(list).turnin) do
    local t = list[j]
    if t.q and not seen[t.q] and St.QuestReady(t.q) then
      local tw = wpos(t)
      if tw and tw[3] == w[3] and (tw[1] - w[1]) ^ 2 + (tw[2] - w[2]) ^ 2 <= Next.HUB_YD ^ 2 and E.Status(j) == "todo" then
        seen[t.q] = true
        n = n + 1
        xp = xp + ((E.QuestXP and tonumber(t.level)) and E.QuestXP(t.level, L) or 0)
      end
    end
  end
  if n < 3 then return nil end
  return { n = n, xp = math.floor(xp / 50 + 0.5) * 50 }
end

-- "Why not that step next?" - contrastive, the way people ask: the last solve's window scored again with that step
-- forced first, against the best. -> a line for the route list's tooltip, or nil (not in the window the solve looked at)
function Next.WhyNot(i)
  local P, by, res = Next.lastP, Next.lastBy, Next.res
  if not (P and by and res and by[i] and ns.Horizon) then return nil end
  if res.first and res.first.step == i then return "The best next step from where you are." end
  local memo = Next.whyNotMemo or {}
  local v = memo[i]
  if v == nil then
    local was = P.first
    P.first = i
    local forced = ns.Horizon.Solve(P)
    P.first = was
    v = (forced.first and forced.score > -math.huge) and math.max(0, res.score - forced.score) or false
    memo[i] = v
  end
  if v == false then return "Can't come next: something before it has to be done first (or your log is full)." end
  local min = math.floor(v / 60 + 0.5)
  if min < 1 then return "Next instead: about the same - less than a minute in it." end
  return string.format("Next instead: about %d min longer on the way from here.", min)
end
-- a step whose spot moved (the game's quest marker: Spots.lua): what was priced from its old spot goes, and the card's
-- unit of work is drawn again round its new spot (its place and spread were taken from the old one)
function Next.ForgetSpot(s)
  if not s then return end
  tripMemo[s] = nil; for _, row in pairs(tripMemo) do row[s] = nil end
  zoneMemo, startKeys = setmetatable({}, { __mode = "k" }), 0 -- destinations are shared by cell
  deferMemo[s], travelMemo[s], groundMemo[s] = nil, nil, nil
  local C = Next.commit
  if C and C.set and C.set[s] then
    Next.commit = nil
    local E = ns.Engine
    if E and E.CardAt then pcall(Next.CommitShown, E.CardAt()) end
  end
end
