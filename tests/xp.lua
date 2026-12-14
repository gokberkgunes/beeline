-- Run from the repository root with lua tests/xp.lua
local XP=dofile("tools/simulator/xp.lua")
local world=dofile("tools/simulator/world.lua")
local opts={plan="human-mage",from=1,cap=25,completed={},log={},taxi={},spells={}}
local p=world(opts)
local totals=XP.new(p)
assert(UnitXPMax()==400 and totals:rate()==0)
assert(totals:award(p.steps[1])==0)
assert(totals:award(p.steps[2])==50)
assert(totals.quest==40 and totals.ambient==10)
p.now=p.now+90
assert(totals:rate()==2000)
assert(totals:award({k="obj",text="Use an item",work=220})==0)
assert(totals:award({k="obj",text="Kill 1 mob",work=22,level=1})==50)
assert(totals:award({k="turnin",q=9999999})==0 and totals.missing==1)
assert(totals.gained==100 and UnitXP()==100)
local ref,hours=XP.reference(p.ns,BeelineData)
assert(hours==81.5 and math.abs(ref*hours-4084700)<0.001)

opts.xp=390
p=world(opts)
totals=XP.new(p)
assert(totals:award(p.steps[2])==50)
assert(UnitLevel()==2 and UnitXP()==40 and UnitXPMax()==900)
assert(totals:award({k="grind",level=4,xp=100})==2360)
assert(UnitLevel()==4 and UnitXP()==100)

opts.level,opts.xp=8,0
p=world(opts)
totals=XP.new(p)
assert(totals:award({k="turnin",q=7})==170) -- 170 base, 80% for six levels below, plus ambient
assert(totals.quest==136 and totals.ambient==34)
assert(totals:award({k="obj",text="Kill 2 mobs",work=44,level=1})==0)

opts.level,opts.xp=59,209795
p=world(opts)
totals=XP.new(p)
assert(totals:award({k="obj",text="Slay 3 mobs",work=66,level=59})==5)
assert(UnitLevel()==60 and UnitXP()==0 and totals.gained==5)
assert(totals:award({k="turnin",q=7})==0)
print("PASS XP rates, rewards, level carry, gray mobs and cap")
