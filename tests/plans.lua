-- Run from the repository root with lua tests/plans.lua addon/Beeline_Starter_*/Plan.lua
-- Check static quest order on the main leveling route in every supplied bundle.
assert(#arg > 0, "Supply at least one starter Plan.lua")
local total = 0
-- Prerequisites and deliveries affected by the starter quest and visit edits.
local requires = { [632]=631, [95615]=95613, [5210]=5154, [5168]=5210, [5181]=5210 }
local deliveries = { [34]=true, [631]=true, [632]=true, [95615]=true, [690]=true, [6030]=true, [8276]=true,
  [96081]=true, [95219]=true, [95122]=true, [95124]=true, [7732]=true, [1218]=true, [6623]=true }
for _, path in ipairs(arg) do
  BeelineStarter, BeelineRoutes = {}, nil
  dofile(path)
  local name, build = next(BeelineStarter)
  local horde = ({orc=true, troll=true, undead=true, tauren=true, skybornehorde=true})[name:match("^(%a+)-")]
  build()
  local steps = BeelineRoutes[1].steps
  assert(#steps > 0, name)
  local finished = {}
  local ids, accepted = {}, {}
  for i, step in ipairs(steps) do
    assert(step.id and not ids[step.id], name .. " missing or repeated step ID at " .. i)
    ids[step.id] = true
    if step.k == "accept" then
      local pre = requires[step.q]
      if pre then
        assert(finished[pre], name .. " accepts " .. step.q .. " before handing in " .. pre)
      end
      accepted[step.q] = i
    elseif step.k == "turnin" and deliveries[step.q] then
      assert(accepted[step.q], name .. " missing pickup for " .. step.q)
    end
    if horde and step.k == "obj" and step.q == 1218 then
      assert(finished[1147], name .. " crosses to the Swamp before finishing Thousand Needles")
    end
    if step.q then
      if step.k == "accept" then
        finished[step.q] = nil
      elseif step.k == "turnin" then
        finished[step.q] = i
      elseif step.k == "obj" and finished[step.q] then
        error(string.format("%s quest %d has objective %d after hand-in %d", name, step.q, i, finished[step.q]))
      end
    end
  end
  -- Keep the pickups and deliveries on their respective continent circuits.
  if accepted[2866] and finished[96081] then
    assert(finished[96081] < accepted[2866], name .. " crosses to Feralas before finishing Riverglades")
  end
  if horde then
    assert(finished[7732] and accepted[95124] and finished[7732] < accepted[95124],
      name .. " crosses to Riverglades before finishing Orgrimmar")
  end
  if horde and not name:match("%-mage$") then
    assert(accepted[6608] and accepted[6623] == accepted[6608]+1, name .. " separate Orgrimmar pickup")
    assert(finished[6623], name .. " missing Horde Trauma hand-in")
  end
  total = total + #steps
end
print(string.format("Checked %d main routes and %d steps", #arg, total))
