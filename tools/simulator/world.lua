-- Standalone process only. Substitute the client API, never the engine's pick or status functions.
return function(opts)
  local race, class = opts.plan:match("^(%a+)%-(%a+)$")
  assert(race, "expected race-class (for example human-mage)")
  local horde = { orc=true, troll=true, tauren=true, undead=true, skybornehorde=true }
  local faction = horde[race] and "Horde" or "Alliance"
  local function addon(name, ns)
    assert(loadfile("addon/Beeline/" .. name .. ".lua"))("Beeline", ns)
  end
  dofile("addon/Beeline_Starter_" .. race .. "_" .. class .. "/Plan.lua")
  BeelineStarter[opts.plan]()
  BeelineData = BeelineRoutes[1]
  local steps = BeelineData.steps
  -- --add: put quests the main route leaves out back on it, from the plan's zone routes ("Zone: ..."),
  -- which carry their pick-up, objectives and hand-in with places and work. A quest's steps go in
  -- together after the main route's stop on the pick-up's map nearest in level, then in distance;
  -- a prerequisite that is neither on the main route nor added comes along. The live solve orders
  -- them from there. Before the engine loads, so its step keys and indexes see the final list.
  if opts.add and #opts.add > 0 then
    assert(opts.from == 1, "--add needs a run from the start")
    local onMain, groups = {}, {}
    for _, s in ipairs(steps) do if s.q then onMain[s.q] = true end end
    for r = 2, #BeelineRoutes do
      local R = BeelineRoutes[r]
      if R.zoneRoute then
        for _, s in ipairs(R.steps or {}) do
          local q = s.q
          if q and not onMain[q] and (s.k == "accept" or s.k == "obj" or s.k == "turnin") then
            local g = groups[q]
            if not g then g = { route = r, list = {} }; groups[q] = g end
            if g.route == r then g.list[#g.list + 1] = s end
          end
        end
      end
    end
    local pre = {}
    assert(loadfile("addon/Beeline/QuestData.lua"))("Beeline", pre)
    local want, order = {}, {}
    local function take(q)
      if want[q] or onMain[q] then return end
      local g = assert(groups[q], "quest " .. q .. " has no zone-route steps in this plan")
      want[q] = true
      local p = pre.QUEST_PRE and pre.QUEST_PRE[q]
      for _, x in ipairs(p and p.g or {}) do if groups[x] then take(x) end end
      if p and p.s then
        local met = false
        for _, x in ipairs(p.s) do if onMain[x] or want[x] then met = true end end
        if not met then for _, x in ipairs(p.s) do if groups[x] then take(x); break end end end
      end
      order[#order + 1] = q
    end
    for _, q in ipairs(opts.add) do take(q) end
    local function d(a, b) return ((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) ^ 0.5 end
    local added = 0
    for _, q in ipairs(order) do
      local g = groups[q].list
      local first = g[1]
      local ql = tonumber(first.level) or 1
      local best, bestScore
      for i, s in ipairs(steps) do
        if s.m == first.m and s.x and first.x and tonumber(s.lvl) then
          local score = math.abs(tonumber(s.lvl) - ql) * 10 + d(s, first)
          if not bestScore or score < bestScore then best, bestScore = i, score end
        end
      end
      assert(best, "no main-route stop on quest " .. q .. "'s map")
      -- (visited only far above the quest's level, it would be gray there: nothing to test)
      assert(math.abs(tonumber(steps[best].lvl) - ql) <= 5, "quest " .. q .. ": the main route is on its map only at level "
        .. steps[best].lvl .. ", it is level " .. ql)
      for n, s in ipairs(g) do
        local c = {}
        for k, v in pairs(s) do c[k] = v end
        c.lvl, c.added = steps[best].lvl, true
        table.insert(steps, best + n, c)
      end
      added = added + 1
    end
    opts.added = order
  end
  -- --nobind N,N: take the main route's Nth bind steps (counted from 1, in route order) off the plan, as a plan without
  -- them would be. tools/simulator/binds.lua searches which binds pay.
  if opts.nobind and #opts.nobind > 0 then
    local drop = {}
    for _, k in ipairs(opts.nobind) do drop[k] = true end
    local seen = 0
    for i = 1, #steps do
      local s = steps[i]
      if s and s.k == "bind" then seen = seen + 1; if drop[seen] then s._drop = true end end
    end
    for i = #steps, 1, -1 do if steps[i]._drop then table.remove(steps, i) end end
  end
  assert(steps[opts.from], "start index outside route")
  addon("Nav/Index")
  local p = { now=10000, level=1, xp=0, log={}, readyAt=0, spells={}, bags={}, steps=steps }
  local ns = { ENGLISH=true, planKey={starter=opts.plan}, char={manualDone={}, skipped={}, history={}},
    db={smartNext=not opts.baseline, questDifficulty=opts.easier and "easier" or "normal", buyAH=not opts.noah} }
  p.ns = ns
  BeelineDB, BeelineChar = ns.db, ns.char
  local map = {}
  function LibStub(name) assert(name == "HereBeDragons-2.0", name); return map end
  function map:GetWorldCoordinatesFromZone(x,y,m)
    local b = BeelineNavIndex[m]
    if b and x and y then return b[3]+x*(b[5]-b[3]), b[4]+y*(b[6]-b[4]), b[2] end
  end
  function map:GetPlayerZonePosition() return p.x,p.y,p.m end
  function map:GetPlayerWorldPosition() return self:GetWorldCoordinatesFromZone(p.x,p.y,p.m) end
  C_Map = {GetMapInfo=function(m) return {name=ns.Util.ZONE_EN[m] or tostring(m)} end}
  function UnitLevel() return p.level end
  function UnitXP() return p.xp end
  function UnitXPMax() return ns.XP_TO_LEVEL[p.level] end
  function UnitFactionGroup() return faction end
  local raceTokens = {undead="Scourge", nightelf="NightElf", skybornehorde="WindshaperSkyborne"}
  function UnitRace() return race, raceTokens[race] or race:gsub("^%l",string.upper) end
  function UnitClass() return class, class:upper() end
  function GetTime() return p.now end
  function time() return math.floor(p.now) end
  function debugprofilestop() return os.clock()*1000 end
  function GetBindLocation() return p.inn and p.inn.name end
  -- (the hearthstone, and what the player bought at an auction house: p.bags)
  function GetItemCount(id) return id == 6948 and 1 or p.bags[id] or 0 end
  function IsPlayerSpell(id) return p.spells[id] or false end
  function IsInInstance() return false end
  function wipe(t) for k in pairs(t) do t[k]=nil end; return t end
  function ns.Is(fn, ...) return fn and fn(...) and true or false end
  function ns.StarterKey() return opts.plan end
  function ns.LogError(tag, err) error(tag .. ": " .. tostring(err)) end
  function ns.Call(fn, ...) return true, fn(...) end
  -- Refresh and verification run explicitly after each action, without UI timers.
  C_Timer = {After=function() end}
  function ns.MaybeYield() end
  function ns.OnFreshSession() end
  function ns.Around() end
  local events = {}
  function ns.On(ev, fn)
    events[ev] = events[ev] or {}
    table.insert(events[ev], fn)
  end
  function ns.Fire(ev, ...)
    for _,fn in ipairs(events[ev] or {}) do fn(...) end
  end
  if opts.why then function ns.Why(tag, text) print("  "..tag.." "..text) end end
  for _,name in ipairs({"Jobs","Routes","Horizon","State","Util","PvpQuests","FlightMasters","Vendors","AuctionData",
    "Engine","Engine/Inserts","Engine/Focus","Engine/Trips","TravelData","Travel","QuestData","Chains","Zones","Next"}) do addon(name,ns) end
  ns.Jobs.SYNC = true
  if opts.nohub then ns.Next.rules.hub=false end
  if opts.noobjectives then ns.Next.rules.objectives=false end
  if opts.legacytravel then ns.Travel.AFK_WEIGHT=0.35 end
  ns.FLIGHT, ns.VENDORS = ns.FLIGHT_BY[faction], ns.VENDORS_BY[faction]
  local S,E = ns.State,ns.Engine
  function ns.HearthCooldown() return math.max(0,p.readyAt-p.now) end
  function S.Quest(q) return p.log[q] end
  function S.LogCount() local n=0; for _ in pairs(p.log) do n=n+1 end; return n end
  function S.MaxLog() return opts.cap end
  function S.LogFull() return S.LogCount() >= S.MaxLog() end
  function S.LogQuests()
    local ids = {}
    for id in pairs(p.log) do ids[#ids+1]=id end
    table.sort(ids)
    return ipairs(ids)
  end
  function p:move(s)
    if not (s and s.m and s.x and s.y and BeelineNavIndex[s.m]) then return false end
    self.m,self.x,self.y = s.m,s.x,s.y
    return true
  end
  function p:accept(q)
    local entry = {on=true, objectives={}, byStep={}, complete=true}
    for _,i in ipairs(E.ObjStepsOf(q)) do
      local s = steps[i]
      local o = s.o or (#entry.objectives+1)
      entry.objectives[o] = entry.objectives[o] or {text=s.match or s.text or "", finished=false, have=0, need=1}
      entry.byStep[s] = entry.objectives[o] -- (by the step itself: a stop the engine inserts moves the indexes)
      entry.complete = false
    end
    -- items to collect that you already carry (bought at an auction house) count the moment you take the quest
    local all = next(entry.objectives) ~= nil
    for s, o in pairs(entry.byStep) do
      local id = s.match and ns.AH_ITEMS and ns.AH_ITEMS[s.match]
      if id and (self.bags[id] or 0) >= (tonumber((s.text or ""):match("(%d+)")) or 1) then o.finished, o.have = true, 1 end
    end
    for _, line in pairs(entry.objectives) do if not line.finished then all = false end end
    if all then entry.complete = true end
    self.log[q] = entry
  end
  function p:apply(i, seed)
    local s = steps[i]
    local k,q = s.k,s.q
    if k == "accept" then
      self:accept(q)
    elseif k == "obj" then
      if not self.log[q] and seed then self:accept(q) end
      local entry = assert(self.log[q], "objective without pickup")
      -- The simulated player knows which location they visited. The addon must
      -- match the resulting log lines itself, including ambiguous objective text.
      local o = assert(entry.byStep[s])
      o.finished,o.have=true,1
      if seed or (opts.assume and not E.ObjectiveFor(s)) then ns.char.manualDone[E.Key(i)]=true end
      entry.complete=true
      for _,line in pairs(entry.objectives) do if not line.finished then entry.complete=false end end
    elseif k == "turnin" then
      -- (the items it asked for go with it)
      for _, j in ipairs(E.ObjStepsOf(q)) do
        local t = steps[j]
        local id = t.match and ns.AH_ITEMS and ns.AH_ITEMS[t.match]
        if id and self.bags[id] then self.bags[id] = math.max(0, self.bags[id] - (tonumber((t.text or ""):match("(%d+)")) or 1)) end
      end
      self.log[q],S.completed[q]=nil,true
    else
      ns.char.manualDone[E.Key(i)] = true
      if k == "bind" then
        self.inn = {m=s.m,x=s.x,y=s.y,name=s.bind or s.zone or ns.Util.ZoneEN(s.m)}
        ns.char.boundAt = self.inn
      elseif k == "train" and not opts.nospells then
        -- The planner teaches class travel spells at its trainer visits (mage teleports at the
        -- "level 20/22 spells" stop, Teleport: Moonglade at the druid's level 10 stop). A seeded
        -- step uses the level the plan expects there; a live one the character's real level.
        local level = seed and (tonumber(s.lvl) or 1) or self.level
        for _,sp in ipairs(ns.Travel.SPELLS) do
          if sp.spell and sp.class == class and level >= (sp.level or 1)
            and (not sp.faction or sp.faction == faction:lower()) then
            if not self.spells[sp.spell] then self.learned = (self.learned or 0) + 1 end
            self.spells[sp.spell] = true
          end
        end
      elseif k == "ah" then
        -- the auction house has everything on the list (the simulator's market never runs dry)
        for _, it in ipairs(s.items or {}) do self.bags[it[2]] = (self.bags[it[2]] or 0) + it[3] end
      elseif k == "fp" then
        local name=s.fp
        for _,f in ipairs(ns.FLIGHT[s.m] or {}) do if f[3]==s.npc then name=f[4] end end
        if name then S.knownTaxi[name]=true; S.taxiGen=S.taxiGen+1 end
      end
    end
  end
  -- Replay earlier actions without advancing the clock or scoring their travel.
  for i=1,opts.from-1 do
    local s=steps[i]
    p:apply(i,true)
    if s.k=="hearth" then p:move(p.inn)
    elseif s.k=="fly" then p:move(E.TripStop(s))
    elseif not s.unknown then p:move(s) end
  end
  if not p.m then assert(p:move(steps[1]),"use a route with a mapped start") end
  if opts.at then assert(p:move(opts.at),"unknown starting map") end
  p.level = opts.level or E.PlanLevel(opts.from) or p.level
  p.xp = opts.xp or 0
  assert(p.xp>=0 and (p.xp==0 or p.xp<UnitXPMax()),"starting XP must be within the current level")
  for _,q in ipairs(opts.completed) do S.completed[q],p.log[q]=true,nil end
  for _,q in ipairs(opts.log) do assert(not S.completed[q],"already completed quest "..q); p:accept(q) end
  for _,id in ipairs(opts.spells) do p.spells[id]=true end
  -- --skip: the player pressed Skip on these quests' pickups (the engine cuts their chains too)
  -- --hearth: the hearthstone cooldown the client reports (the addon assumes an hour until it sees one)
  if opts.hearth then ns.char.hearthDur=opts.hearth end
  for _,q in ipairs(opts.skip or {}) do ns.char.skipQ=ns.char.skipQ or {}; ns.char.skipQ[q]=true end
  for _,id in ipairs(opts.taxi) do S.knownTaxi[assert(ns.TAXI_NAME[id],"unknown taxi node "..id)]=true end
  assert(S.LogCount()<=opts.cap,"starting quest log exceeds cap")
  E.FindPlace()
  E.placeReady=true
  return p
end
