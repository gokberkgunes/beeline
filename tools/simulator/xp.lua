-- Award only work the simulated player actually completed. Use the same assumptions
-- as Ready.XpFrom in Zones.lua, with the player's level at each action.
local XP = {}

function XP.new(p)
  local ns = p.ns
  local totals = {quest=0, ambient=0, kills=0, grind=0, missing=0, gained=0}
  local remaining = ns.Ready.XpTo60()
  local start = p.now
  local carry = 0
  function totals:award(s)
    local old = self.gained
    local function gain(kind, amount)
      local n = math.min(remaining,amount)
      self[kind] = self[kind]+n
      self.gained = self.gained+n
      remaining = remaining-n
      p.xp = p.xp+n
      while p.level < 60 and p.xp >= ns.XP_TO_LEVEL[p.level] do
        p.xp = p.xp-ns.XP_TO_LEVEL[p.level]
        p.level = p.level+1
        ns.Fire("PLAYER_LEVEL_UP",p.level)
      end
    end
    if s.k=="turnin" then
      local reward = ns.QuestXp(s.q,p.level)
      if not reward then self.missing=self.missing+1; return 0 end
      gain("quest",reward)
      local bonus = carry+reward*ns.Ready.AMBIENT
      carry = bonus-math.floor(bonus)
      gain("ambient",math.floor(bonus))
    elseif s.k=="obj" and s.work then
      local text = s.text or ""
      if text:find("^Kill %d") or text:find("^Slay %d") or text:find("^Collect %d") then
        local count = math.floor(s.work/ns.Ready.SEC_PER_KILL+0.5)
        local mob = tonumber(s.level) or p.level
        for _=1,count do
          if p.level>=60 then break end
          gain("kills",ns.Ready.KillXp(mob,p.level))
        end
      end
    elseif s.k=="grind" then
      local need = (s.xp or 0)-p.xp
      for l=p.level,s.level-1 do need=need+ns.XP_TO_LEVEL[l] end
      if s.level>=p.level then gain("grind",math.max(0,need)) end
    end
    return self.gained-old
  end
  function totals:rate()
    local elapsed = p.now-start
    return elapsed>0 and self.gained*3600/elapsed or 0,elapsed
  end
  return totals
end

function XP.reference(ns,route)
  local meta=route.meta
  if not (meta and meta.startLevel==1 and meta.target==60 and meta.hoursTo and meta.hoursTo>0) then return end
  local need=0
  for l=1,59 do need=need+ns.XP_TO_LEVEL[l] end
  return need/meta.hoursTo,meta.hoursTo
end

-- The planner's own per-step model: walk the route in plan order, award XP with the same
-- formulas as XP.new and add each step's recorded seconds (dt, which carries the trip into
-- that step). Returns hours to 60 and the step index where 60 is reached. The plan's
-- meta.hoursTo is lower than this for most routes, so the planner must count XP or time
-- that the shipped step data does not show. This is the closest reproducible target.
function XP.stepModel(ns,steps)
  local T,R=ns.XP_TO_LEVEL,ns.Ready
  local L,x,t,carry=1,0,0,0
  local function gain(n)
    x=x+n
    while L<60 and x>=T[L] do x=x-T[L]; L=L+1 end
  end
  for i,s in ipairs(steps) do
    t=t+(tonumber(s.dt) or 0)
    if s.k=="turnin" then
      local reward=ns.QuestXp(s.q,L) or 0
      local bonus=carry+reward*R.AMBIENT
      carry=bonus-math.floor(bonus)
      gain(reward+math.floor(bonus))
    elseif s.k=="obj" and s.work then
      local text=s.text or ""
      if text:find("^Kill %d") or text:find("^Slay %d") or text:find("^Collect %d") then
        for _=1,math.floor(s.work/R.SEC_PER_KILL+0.5) do
          if L>=60 then break end
          gain(R.KillXp(tonumber(s.level) or L,L))
        end
      end
    end
    if L>=60 then return t/3600,i end
  end
end

return XP
