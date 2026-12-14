-- Run from the repository root. See tools/simulator/README.md.
local opts = {plan="human-mage",from=1,cap=25,completed={},log={},taxi={},spells={},skip={},add={},nobind={}}
local flags = {travel=true,legacytravel=true,nohub=true,noobjectives=true,splits=true,compare=true,baseline=true,nospells=true,noah=true,keepgray=true,easier=true,why=true,quiet=true,strict=true,assume=true,order=true}
local function integer(value,key)
  local n=tonumber(value)
  assert(n and n>0 and n%1==0, "expected positive integer for "..key)
  return n
end
local pos=1
while pos<=#arg do
  local key=arg[pos]:match("^%-%-([a-z]+)$")
  if key=="help" then
    print([[lua tools/simulate.lua [--plan human-mage] [--from INDEX] [--steps N] [--level N] [--xp N] [--to LEVEL]
  [--at MAP,X,Y] [--cap N] [--log IDS] [--completed IDS] [--taxi IDS] [--spells IDS] [--skip IDS] [--add IDS] [--nobind N,N] [--quests N] [--hearth SECONDS] [--jitter SEED]
  [--baseline | --compare] [--travel] [--legacytravel] [--nohub] [--noobjectives] [--nospells] [--noah] [--keepgray] [--order] [--splits] [--easier] [--why] [--quiet] [--strict] [--assume]
Use fractional coordinates and comma-separated numeric IDs.]])
    return
  elseif flags[key] then opts[key]=true
  else
    assert(key and (opts[key]~=nil or key=="level" or key=="at" or key=="steps" or key=="to" or key=="xp" or key=="quests" or key=="hearth" or key=="jitter"),"unknown option "..arg[pos])
    pos=pos+1
    local v=assert(arg[pos],"missing value for "..key)
    if key=="plan" then opts.plan=v
    elseif key=="xp" and v=="0" then opts.xp=0
    elseif key=="at" then
      local m,x,y=v:match("^(%d+),([%d.]+),([%d.]+)$")
      x,y=tonumber(x),tonumber(y)
      assert(x and y and x<=1 and y<=1,"expected MAP,X,Y with X and Y in 0..1")
      opts.at={m=tonumber(m),x=x,y=y}
    elseif type(opts[key])=="table" then
      for id in (v..","):gmatch("(.-),") do table.insert(opts[key],integer(id,key)) end
    else opts[key]=integer(v,key) end
  end
  pos=pos+1
end
assert(not opts.level or opts.level<=60,"level must be 1..60")
assert(not opts.to or opts.to<=60,"target level must be 2..60")
assert(not (opts.compare and opts.baseline),"choose --compare or --baseline")
opts.steps=opts.steps or (opts.to and 5000 or 30)
local world=dofile("tools/simulator/world.lua")
local run=dofile("tools/simulator/run.lua")
local function simulate()
  local player=world(opts)
  assert(not opts.to or opts.to>player.level,"target must exceed starting level")
  local result=run(player,opts)
  local missed=opts.to and result.level<opts.to
  if missed then print("Target level "..opts.to.." not reached") end
  return result, result.blocked or missed or (opts.strict and result.warnings>0)
end
local smart,failed=simulate()
if opts.compare then
  opts.baseline=true
  local baseline,otherFailed=simulate()
  failed=failed or otherFailed
  -- If a route stalls, compare only the portion that both characters completed.
  local shared
  for level=60,2,-1 do
    if smart.levels[level] and baseline.levels[level] then shared=level; break end
  end
  if shared then
    local a,b=smart.levels[shared],baseline.levels[shared]
    print(string.format("Comparison through L%d smart=%.0f XP/h baseline=%.0f XP/h smart_vs_baseline=%+.1f%% time_delta=%+.0fs",
      shared,a.xph,b.xph,100*(a.xph/b.xph-1),a.elapsed-b.elapsed))
  else
    print("No shared level reached. Increase --steps or use --to for a common target.")
  end
end
if failed then os.exit(1) end
