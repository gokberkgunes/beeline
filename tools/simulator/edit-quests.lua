-- Apply the measured quest and visit choices to generated starters. Run from the repository root:
-- luajit tools/simulator/edit-quests.lua [--dry] [--quests-only] addon/Beeline_Starter_*/Plan.lua
local alliance = { dwarf=true, gnome=true, human=true, nightelf=true, skyborne=true }
local skipA = {95,154,245,577,651,663,1097,3377,5903,6132,6141,7790,97420}
local skipH = {2861,7790,5156}
local data = {}
assert(loadfile("addon/Beeline/QuestData.lua"))("Beeline", data)

-- Only cut a one-of requirement when the last route alternative is lost.
local function cuts(main, skips)
  local cut, on = {}, {}
  for _, s in ipairs(main) do if s.k == "accept" then on[s.q] = true end end
  for _, q in ipairs(skips) do if on[q] then cut[q] = true end end
  local function lost(pre)
    if not pre then return false end
    for _, q in ipairs(pre.g or {}) do if cut[q] then return true end end
    local any = false
    for _, q in ipairs(pre.s or {}) do
      if cut[q] then any = true elseif on[q] then return false end
    end
    return any
  end
  repeat
    local changed = false
    for q in pairs(on) do
      if not cut[q] and lost(data.QUEST_PRE[q]) then cut[q], changed = true, true end
    end
  until not changed
  return cut, on
end

-- Collect both Arathi pickups when returning with Malin's Request. Keep any
-- class stops on the way to Stormwind and keep the flight master before the pickups.
local function arathi(steps)
  local start
  for i,s in ipairs(steps) do
    if s.k == "accept" and s.q == 691 then start = i-3 end
    if start and s.k == "turnin" and s.q == 690 then
      if i == start+4 then return end -- already merged
      assert(steps[start].to == 1417 and steps[start+1].k == "fp"
        and steps[start+2].q == 681 and steps[i-1].to == 1417)
      table.remove(steps, start)
      for _ = 1,3 do
        local stop = table.remove(steps, start)
        table.insert(steps, i-2, stop)
      end
      return
    end
  end
end

-- The level 54-55 trunk has the same quest boundaries across Horde starters.
-- Find them by quest rather than position so class training and side trips travel
-- with their visits. Refuse to move a block if a required boundary changes.
local function hordeVisits(steps)
  local function find(kind, q)
    for i,s in ipairs(steps) do if s.k == kind and s.q == q then return i end end
    error("missing " .. kind .. " " .. q)
  end
  local function trip(i)
    while i > 0 and steps[i].k ~= "fly" do i = i-1 end
    assert(i > 0)
    return i
  end
  local sil = trip(find("accept",8277))
  local east = trip(find("accept",5544))
  if east < sil then return steps end
  local org = trip(find("turnin",91547))
  local back = trip(find("turnin",8277))
  local chromie = find("turnin",5154)
  local crater = trip(find("accept",4501))
  local chapel = trip(find("turnin",5241))
  local carlin = find("accept",5210)
  local winter = trip(find("accept",6030))
  local tirisfal = trip(find("accept",5096))
  local duke = find("turnin",6030)
  assert(sil < org and org < back and back < east and east < chromie and chromie < crater)
  assert(crater < chapel and chapel < carlin and carlin < winter and winter < tirisfal and tirisfal < duke)
  assert(steps[carlin-1].k == "fly" and steps[carlin+1].k == "hearth" and steps[duke-1].k == "hearth")
  local route = {}
  local function block(a,b)
    for i=a,b do route[#route+1] = steps[i] end
  end
  block(1,sil-1)
  -- Finish the eastern continent first. Chromie offers Brother Carlin
  -- at the hand-in of The Annals of Darrowshire.
  block(east,chromie)
  block(carlin,carlin)
  block(chromie+1,crater-1)
  -- Take the Orgrimmar delivery before visiting Silithus.
  block(org,back-1)
  block(sil,org-1)
  block(back+1,east-1)
  -- Un'Goro unlocks The New Springs. Collect the Everlook letters on
  -- the same continent, then deliver the Duke's at Light's Hope.
  block(crater,chapel-1)
  block(winter,tirisfal-1)
  block(chapel,carlin-2)
  block(duke,duke)
  block(carlin+2,winter-1)
  block(tirisfal,duke-2)
  block(duke+1,#steps)
  assert(#route == #steps-4)
  return route
end

local function edit(path, dry, questsOnly)
  BeelineStarter = {}
  dofile(path)
  local name, build = next(BeelineStarter)
  build()
  local race = name:match("^(%a+)-")
  local main = BeelineRoutes[1].steps
  local cut, on = cuts(main, alliance[race] and skipA or skipH)
  local want = {}
  if alliance[race] then
    if race == "human" then want = {34} end
    -- Only visit the bridge on plans already going there for Hearts of the Lost.
    if on[87318] then want[#want+1] = 631; want[#want+1] = 632 end
    want[#want+1] = 95615
  end
  local f = assert(io.open(path))
  local text = f:read("*a")
  f:close()
  -- Match the source to the loaded steps, including steps with nested guidance tables.
  local raw, zone, first, last, pos = {}, {}, nil, nil, 1
  local maxID = 0
  for i, route in ipairs(BeelineRoutes) do
    if route.steps then
      local _, start = text:find("\n    steps = {\n", pos, true)
      pos = assert(start, name) + 1
      if i == 1 then first = pos end
      for _, s in ipairs(route.steps) do
        local a, b, line = text:find("^      (%b{}),\n", pos)
        assert(a and line:find("id = " .. s.id .. "[, ]"), name .. " step " .. s.id)
        raw[s], pos = line, b + 1
        if i == 1 then
          maxID = math.max(maxID, s.id)
        elseif route.zoneRoute and s.q and (s.k == "accept" or s.k == "obj" or s.k == "turnin") then
          local group = zone[s.q] or {route=i}
          zone[s.q] = group
          if group.route == i then group[#group+1] = s end
        end
      end
      if i == 1 then last = pos end
    end
  end

  local out, removed, added = {}, 0, 0
  for _, s in ipairs(main) do
    if cut[s.q] then removed = removed + 1 else out[#out+1] = s end
  end
  for _, q in ipairs(want) do
    if not on[q] and zone[q] then
      local group = zone[q]
      local pickup = group[1]
      assert(pickup.k == "accept" and group[#group].k == "turnin")
      -- As in --add, prefer a nearby stop at the quest level. Follow-ups go
      -- directly after the prerequisite at the same giver, never before it.
      local pre = ({[632]=631, [95615]=95613})[q]
      local at, best
      for i, s in ipairs(out) do
        if s.m == pickup.m and s.x and s.lvl and (not pre or (s.q == pre and s.k == "turnin")) then
          local score = 10 * math.abs(s.lvl - pickup.level) + math.sqrt((s.x-pickup.x)^2 + (s.y-pickup.y)^2)
          if not best or score < best then at, best = i, score end
        end
      end
      local anchor = assert(out[at], name .. " missing anchor for " .. q)
      assert(math.abs(anchor.lvl - pickup.level) <= 5)
      if pre then
        raw[anchor] = raw[anchor]:gsub(', chainEnd = "[^"]+", note = "The chain ends here[^"]+"', '')
      end
      for j, s in ipairs(group) do
        maxID, added = maxID + 1, added + 1
        s.lvl, s.sec = anchor.lvl, anchor.sec
        raw[s] = raw[s]:gsub(", id = %d+", ", id = " .. maxID)
          :gsub(", lvl = %d+", ", lvl = " .. anchor.lvl)
          :gsub(", sec = %d+", ", sec = " .. anchor.sec)
          :gsub(", g = %b{}", "")
        table.insert(out, at+j, s)
      end
    end
  end

  if not questsOnly then
    if alliance[race] then arathi(out) else out = hordeVisits(out) end
  end
  -- When a skipped quest was the entire excursion, neither flight remains.
  for i = #out-2, 2, -1 do
    if out[i].k == "fly" and out[i+1].k == "fly" and out[i-1].m
      and out[i-1].m == out[i+1].to and out[i+2].m == out[i-1].m then
      table.remove(out, i+1)
      table.remove(out, i)
    end
  end

  local lines, previous = {}, {}
  local retained = {}
  for _,s in ipairs(out) do retained[s.id] = true end
  for i,s in ipairs(main) do previous[s] = main[i-1] end
  for i,s in ipairs(out) do
    local line = raw[s]
    -- Paths and transfer notes describe the original approach. Guidance
    -- also refers to steps by ID, which must still exist on this route.
    if previous[s] ~= out[i-1] then
      line = line:gsub(', wp = "[^"]+"', '')
      if s.k == "fly" then line = line:gsub(', note = "[^"]+"', '') end
    end
    if s.g and ((s.g.to and not retained[s.g.to]) or previous[s] ~= out[i-1]) then
      line = line:gsub(", g = %b{}", "")
    end
    lines[i] = "      " .. line .. ",\n"
  end
  local result = text:sub(1,first-1) .. table.concat(lines) .. text:sub(last)
  print(string.format("%-24s %d quest steps removed, %d added, %d trips removed",
    name, removed, added, #main - removed + added - #out))
  if result ~= text then
    assert((loadstring or load)(result, path))()
    BeelineStarter[name]()
    local steps = BeelineRoutes[1].steps
    assert(#steps == #out)
    local seen = {}
    for i,s in ipairs(steps) do
      assert(not seen[s.id] and s.k == out[i].k and s.q == out[i].q and s.sec == out[i].sec)
      seen[s.id] = true
    end
    if not dry then
      f = assert(io.open(path, "w"))
      assert(f:write(result))
      assert(f:close())
    end
  end
end

local dry, questsOnly, files = false, false, {}
for _, a in ipairs(arg) do
  if a == "--dry" then dry = true
  elseif a == "--quests-only" then questsOnly = true
  else files[#files+1] = a end
end
assert(#files > 0, "supply starter Plan.lua files")
for _, path in ipairs(files) do edit(path, dry, questsOnly) end
