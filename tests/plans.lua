-- Run from the repository root with lua tests/plans.lua addon/Beeline_Starter_*/Plan.lua
-- Check static quest order on the main leveling route in every supplied bundle.
assert(#arg > 0, "Supply at least one starter Plan.lua")
local total = 0
-- Prerequisites and deliveries affected by the starter quest and visit edits.
local requires = { [632]=631, [95615]=95613, [5210]=5154, [5168]=5210, [5181]=5210 }
local deliveries = { [34]=true, [631]=true, [632]=true, [95615]=true, [690]=true, [6030]=true, [8276]=true }
for _, path in ipairs(arg) do
  BeelineStarter, BeelineRoutes = {}, nil
  dofile(path)
  local name, build = next(BeelineStarter)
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
  total = total + #steps
end
print(string.format("Checked %d main routes and %d steps", #arg, total))
