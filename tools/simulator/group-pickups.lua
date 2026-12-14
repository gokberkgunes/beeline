-- Pick up Horde Trauma during the earlier Orgrimmar visit.
-- luajit tools/simulator/group-pickups.lua [--dry] addon/Beeline_Starter_*/Plan.lua
local dry = arg[1] == "--dry"
local function edit(path)
  BeelineStarter = {}
  dofile(path)
  local key, build = next(BeelineStarter)
  build()
  local steps = BeelineRoutes[1].steps
  local pickup = {}
  for i,s in ipairs(steps) do
    if s.k == "accept" then pickup[s.q] = i end
  end
  -- Mages still need the second Orgrimmar trip for Deino.
  local i, at = pickup[6623], pickup[6608]
  if not i or key:match("%-mage$") then return end
  assert(at, key .. " missing Lumak pickup")
  if i == at+1 then return end
  local s, anchor = steps[i], steps[at]
  assert(at < i and s.m == 1454 and anchor.m == s.m and steps[at+1].k == "hearth", key)
  assert(steps[i-2].m == 1445 and steps[i-1].k == "fly" and steps[i-1].to == s.m
    and steps[i+1].k == "fly" and (steps[i+1].to == 1445 or steps[i+1].to == 1413), key)
  local f = assert(io.open(path))
  local text = f:read("*a")
  f:close()
  local _, pos = text:find("\n    steps = {\n",1,true)
  local prefix, lines = text:sub(1,assert(pos)), {}
  for n,t in ipairs(steps) do
    local _,last,line = text:find("^(      %b{},\n)", pos+1)
    assert(line and line:find(", id = " .. t.id .. "[, ]"),key .. " step " .. n)
    lines[n], pos = line, last
  end
  local moved = lines[i]:gsub("sec = %d+", "sec = " .. anchor.sec)
    :gsub(', wp = "[^"]+"', ''):gsub(", walk = %d+", "")
  if anchor.lvl then moved = moved:gsub(", lvl = %d+", ", lvl = " .. anchor.lvl) end
  lines[at] = lines[at] .. moved
  lines[i-1], lines[i] = "", ""
  -- Drop the return flight only when the player is already in Dustwallow.
  if steps[i-2].m == steps[i+1].to then lines[i+1] = "" end
  lines[i+2] = lines[i+2]:gsub(', wp = "[^"]+"', '')
  local result = prefix .. table.concat(lines) .. text:sub(pos+1)
  assert((loadstring or load)(result,path))()
  BeelineStarter[key]()
  print(key,s.q)
  if dry then return end
  f = assert(io.open(path,"w"))
  assert(f:write(result))
  assert(f:close())
end
local first = dry and 2 or 1
assert(arg[first], "supply starter Plan.lua files")
for i=first,#arg do edit(arg[i]) end
