-- Exercise the actual engine with the simulated client, independently of CLI formatting.
local opts={plan="orc-rogue",from=533,cap=25,completed={},log={},taxi={},spells={}}
local p=dofile("tools/simulator/world.lua")(opts)
local E,S=p.ns.Engine,p.ns.State
local list=p.steps
local i,j=535,541
local q=98095
assert(list[i].q==q and list[j].q==q and list[i].match==list[j].match)
p:apply(533)
p:apply(i)
assert(E.Status(i)=="done")
assert(E.Status(j)=="todo","a second Credit objective must remain actionable")
assert(not S.QuestReady(q))
local lines=p.log[q].objectives
lines[1].text,lines[2].text="Credit: 1/1","Credit: 0/1"
assert(E.ObjectiveFor(list[j])==lines[2])
list[j].o=1
assert(E.ObjectiveFor(list[j])==lines[1],"explicit objective numbers take priority")
list[j].o=nil
p:apply(j)
assert(S.QuestReady(q))
p:apply(702)
assert(S.IsCompleted(q) and not S.OnQuest(q))
print("PASS simulated quest lifecycle with duplicate objective labels")

-- The plan cursor has passed the watchtowers after an early Everlook hand-in.
-- The flight's next remaining stop needs those objectives in Western Plaguelands.
opts.from,opts.level,opts.completed=2235,56,{6029}
p=dofile("tools/simulator/world.lua")(opts)
E=p.ns.Engine
p.ns.char.floor={[BeelineData.id]=E.Key(2239)}
assert(E.FloorIndex()==2239)
for i=2235,2238 do
  E.ReadPass(E.RefreshInner)
  assert(E.planned==i and E.current==i,"left for Tirisfal before objective "..i.." (plan "..tostring(E.planned)..")")
  p:move(p.steps[i])
  p:apply(i)
end
E.ReadPass(E.RefreshInner)
assert(E.current==2239,"return to Tirisfal once the quest is ready")
print("PASS finish local objectives before traveling to their hand-in")

-- Syndicate Watchman and Vial of Innocent Blood share a camp, but a
-- different rescue site separates them in the route.
opts.from,opts.level,opts.completed=536,26,{}
p=dofile("tools/simulator/world.lua")(opts)
E=p.ns.Engine
local N=p.ns.Next
assert(p.steps[539].q==549 and p.steps[537].q==1066)
assert(not E.CanBatchObjective(539),"earlier stage is unfinished")
p:apply(536)
assert(E.CanBatchObjective(539))
assert(E.Group(539)[1]==537,"include work across intervening stops")
N.rules.objectives=false
assert(#E.Group(539)==0)
N.rules.objectives=true
p:apply(537)
assert(#E.Group(539)==0,"completed work must disappear")
print("PASS group separate active quests in one camp and respect quest order")
