-- Reapply the measured inn changes after generating the starters.
-- luajit tools/simulator/place-binds.lua [--dry] addon/Beeline_Starter_*/Plan.lua
local ns = {}
assert(loadfile("addon/Beeline/Vendors.lua"))("Beeline", ns)
local horde = { orc=true, troll=true, tauren=true, undead=true, skybornehorde=true }

local function edit(path, dry)
  BeelineStarter = {}
  dofile(path)
  local key, build = next(BeelineStarter)
  build()
  local steps = BeelineRoutes[1].steps
  local race, class = key:match("^(%a+)%-(%a+)$")
  local side = horde[race] and "Horde" or "Alliance"
  local drop, after, maxId = {}, {}, 0
  local binds, handins, pickups = {}, {}, {}
  for i,s in ipairs(steps) do
    maxId = math.max(maxId, s.id)
    if s.k == "bind" then binds[#binds+1] = i end
    if s.k == "accept" then pickups[s.q] = i end
    if s.k == "turnin" then handins[s.q] = i end
  end

  -- Bind during an existing visit. Use the same faction and
  -- coordinates as Travel.HearthInn, and the quest step's route section.
  local function add(i, npc, reason)
    assert(i, key .. " missing anchor for " .. npc)
    local s, nextStep = steps[i], steps[i+1]
    if nextStep and nextStep.k == "bind" and nextStep.npc == npc then return end
    for _,v in ipairs(ns.VENDORS_BY[side][s.m] or {}) do
      if v[3] == npc and v[4] == "Innkeeper" then
        maxId = maxId + 1
        after[i] = string.format('      { k = "bind", npc = %q, m = %d, x = %.4f, y = %.4f, zone = %q, r = 8, sec = %d, note = %q, id = %d },\n',
          npc, s.m, v[1], v[2], s.zone, s.sec, reason, maxId)
        return
      end
    end
    error(key .. " missing innkeeper " .. npc)
  end

  if side == "Alliance" and class == "mage" then
    -- City teleports cover the east. Keep Feralas for the trips back
    -- to Kalimdor instead of rebinding in the Hinterlands.
    for _,i in ipairs(binds) do
      if steps[i].npc == "Innkeeper Thulfram" then drop[i] = true end
    end
  elseif side == "Alliance" then
    -- Keep Darkshire through Southshore and Astranaar. Other visits to
    -- both inns remain in place. The next bind is in Booty Bay.
    for j,i in ipairs(binds) do
      if steps[i].npc == "Innkeeper Trelayne" then
        local a, b, c = binds[j+1], binds[j+2], binds[j+3]
        assert(a, key .. " missing bind after Darkshire")
        if steps[a].npc ~= "Innkeeper Skindle" then
          assert(b and c and steps[a].npc == "Innkeeper Anderson" and steps[b].npc == "Innkeeper Kimlya"
            and steps[c].npc == "Innkeeper Skindle", key .. " unexpected bind order")
          drop[a], drop[b] = true, true
        end
      end
    end
    add(handins[86616], "Innkeeper Thulfram", "Bind here for the return to the Hinterlands.")
  else
    -- Orcs and trolls pass the Crossroads before their Silverpine loop.
    if race == "orc" or race == "troll" then
      local i = assert(handins[6365])
      if steps[i+1].npc ~= "Innkeeper Boorand Plainswind" then
        local j, following
        for n,at in ipairs(binds) do
          if at > i then j, following = at, binds[n+1]; break end
        end
        assert(j and following and steps[j].npc == "Innkeeper Bates"
          and steps[following].npc == "Innkeeper Wiley", key .. " unexpected Silverpine bind order")
        drop[j] = true
        add(i, "Innkeeper Boorand Plainswind", "Bind here for the return from Silverpine Forest.")
      end
    end
    if class == "druid" then
      if race == "skybornehorde" then
        add(pickups[94913], "Innkeeper Pala", "Bind here before the trip to Moonglade.")
      else
        add(pickups[5211], "Jessica Chambers", "Bind at Light's Hope before leaving for Kalimdor.")
      end
    elseif class == "mage" then
      for _,i in ipairs(binds) do
        if steps[i].npc == "Jessica Chambers" then drop[i] = true end
      end
    else
      add(handins[379], "Innkeeper Fizzgrimble", "Bind in Gadgetzan for the return to Kalimdor.")
    end
  end

  -- Only rewrite main-route steps. Keep IDs stable and remove stale
  -- paths into steps whose immediate predecessor has changed.
  local f = assert(io.open(path))
  local text = f:read("*a")
  f:close()
  local _,pos = text:find("\n    steps = {\n", 1, true)
  local out = {text:sub(1,assert(pos))}
  local changed, count = false, 0
  for i,s in ipairs(steps) do
    local _,last,line = text:find("^(      %b{},\n)", pos+1)
    assert(line and line:find(", id = " .. s.id .. "[, ]"), key .. " step " .. i)
    pos = last
    if not drop[i] then
      if changed then line = line:gsub(', wp = "[^"]+"', '') end
      out[#out+1] = line
    end
    if after[i] then out[#out+1] = after[i] end
    changed = drop[i] or after[i]
    if changed then count = count + 1 end
  end
  print(key, count)
  if count == 0 then return end
  out[#out+1] = text:sub(pos+1)
  local result = table.concat(out)
  assert((loadstring or load)(result, path))()
  BeelineStarter[key]()
  if dry then return end
  f = assert(io.open(path,"w"))
  assert(f:write(result))
  assert(f:close())
end

local dry = arg[1] == "--dry"
assert(#arg > (dry and 1 or 0), "supply starter Plan.lua files")
for i = dry and 2 or 1, #arg do edit(arg[i], dry) end
