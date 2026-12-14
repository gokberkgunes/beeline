-- Move whole visits, including their inbound trip, to group work by continent.
-- luajit tools/simulator/group-visits.lua [--dry] addon/Beeline_Starter_*/Plan.lua
local dry = arg[1] == "--dry"
local function edit(path)
  BeelineStarter = {}
  dofile(path)
  local key, build = next(BeelineStarter)
  build()
  local steps = BeelineRoutes[1].steps
  local f = assert(io.open(path))
  local text = f:read("*a")
  f:close()
  local _, pos = text:find("\n    steps = {\n", 1, true)
  local prefix, lines, flights = text:sub(1,assert(pos)), {}, {}
  for i,s in ipairs(steps) do
    local _,last,line = text:find("^(      %b{},\n)", pos+1)
    assert(line and line:find(", id = " .. s.id .. "[, ]"), key .. " step " .. i)
    lines[i], pos = line, last
    if s.k == "fly" then flights[#flights+1] = i end
  end
  local count = 0
  -- Move the first visit immediately before the last destination.
  -- Match the full sequence so a new class stop cannot move by accident.
  local function move(destinations)
    for j,i in ipairs(flights) do
      local match = true
      for offset,map in ipairs(destinations) do
        local at = flights[j+offset-1]
        if not at or steps[at].to ~= map then match = false; break end
      end
      if match then
        local second, dest = flights[j+1], flights[j+#destinations-1]
        -- Old boat directions and approach paths assume the old origin.
        for _,at in ipairs({i, second, dest}) do
          -- Preserve the shaman directions to Prate Cloudseer.
          if not (steps[at].to == 1441 and steps[at].lvl) then
            lines[at] = lines[at]:gsub('note = "[^"]+"', 'note = "Follow the travel card to ' .. steps[at].dest .. '."')
          end
          lines[at+1] = lines[at+1]:gsub(', wp = "[^"]+"','')
        end
        local copy = {}
        for n=second,dest-1 do copy[#copy+1] = lines[n] end
        for n=i,second-1 do copy[#copy+1] = lines[n] end
        for n,line in ipairs(copy) do lines[i+n-1] = line end
        count = count + 1
        return
      end
    end
  end
  -- Finish Riverglades and Stormwind before Feralas and Tanaris.
  move({1444,2548,1453,1446})
  -- Finish Thousand Needles before crossing to the Swamp of Sorrows.
  move({1435,1441,1434})
  -- Shamans also see Prate Cloudseer at Freewind Post.
  move({1435,1441,1441,1434})
  -- Finish Feralas and Orgrimmar before crossing to Riverglades and the Hinterlands.
  move({2548,1444,1454,1425})
  print(key,count)
  if count == 0 then return end
  local result = prefix .. table.concat(lines) .. text:sub(pos+1)
  assert((loadstring or load)(result,path))()
  BeelineStarter[key]()
  if dry then return end
  f = assert(io.open(path,"w"))
  assert(f:write(result))
  assert(f:close())
end
local first = dry and 2 or 1
assert(arg[first], "supply starter Plan.lua files")
for i=first,#arg do edit(arg[i]) end
