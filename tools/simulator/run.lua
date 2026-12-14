-- Run one decision at a time. A movement ends at the action's destination.
local XP = dofile("tools/simulator/xp.lua")
return function(p,opts)
  local ns,list = p.ns,p.steps
  local E,S,T = ns.Engine,ns.State,ns.Travel
  local result = {actions=0,warnings=0,travel=0,changes=0,levels={}}
  local sameMap,transit,longest=0,0,{}
  local pickups,handins,peak=0,0,S.LogCount()
  local objectives=0
  local xp = XP.new(p)
  result.xp = xp
  local startLevel = p.level
  local function message(kind,text)
    print(string.format("%s action=%d %s",kind,result.actions+1,text))
  end
  local function warn(text)
    message("WARN",text)
    result.warnings=result.warnings+1
  end
  local function block(text)
    message("STOP",text)
    result.blocked=true
  end
  local function target(s)
    if s.k=="hearth" then return p.inn end
    if s.k=="fly" and s.to then
      local dest=E.TripStop(s)
      if dest then return dest end
      local fm=ns.FLIGHT[s.to] and ns.FLIGHT[s.to][1]
      if fm then return {m=s.to,x=fm[1],y=fm[2]} end
      return nil
    end
    if s.m and s.x and not s.unknown then return s end
  end
  local function journey(s,dest)
    if s.k=="hearth" then return "hearth",T.HEARTH_CAST+T.HEARTH_LOAD,true end
    if not dest then return "local",0 end
    local a={m=p.m,x=p.x,y=p.y}
    local b={m=dest.m,x=dest.x,y=dest.y}
    local trip=E.TravelFor(s)
    if not trip and a.m==b.m then
      local yd=T.WalkYd(a,b)
      if yd then return "walk",yd/T.Speed() end
    end
    local legs,secs,away,_,toll=T.Plan(a,b,{hearth=E.HearthOk(s,p.m,p.x,p.y)})
    if not legs then return nil end
    local modes={}
    local hearth=legs[1] and legs[1].how=="hearth"
    for _,leg in ipairs(legs) do modes[#modes+1]=leg.how end
    -- Cooldown opportunity cost and hostile-town penalties aren't elapsed time.
    return table.concat(modes,"+"),math.max(0,secs-(toll or 0)-(hearth and T.HearthValue() or 0)),hearth,away
  end
  -- A close, available step being left behind is a lead to investigate, not proof
  -- of wasted travel. A later visit may be required by the plan.
  local function nearby(i)
    local me={m=p.m,x=p.x,y=p.y}
    local found
    E.ReadPass(function()
      for j=math.max(1,i-30),math.min(i+60,#list) do
        local t=list[j]
        if j~=i and t.m==p.m and not t.unknown and (t.k=="accept" or t.k=="turnin" or t.k=="obj")
          and (T.WalkYd(me,t) or math.huge)<=100 and E.Status(j)=="todo" and E.Available(j) then
          found=j
          break
        end
      end
    end)
    return found
  end
  -- What is in the log, with the engine's status for each of the quest's plan steps.
  local function leftInLog()
    for _,q in S.LogQuests() do
      local where={}
      E.ReadPass(function()
        for j,t in ipairs(list) do
          if t.q==q and (t.k=="obj" or t.k=="turnin") then where[#where+1]=string.format("%s@%d=%s",t.k,j,E.Status(j) or "?") end
        end
      end)
      print(string.format("LEFT q=%d %s %s",q,S.QuestReady(q) and "ready" or "unfinished",
        #where>0 and table.concat(where," ") or "no plan steps"))
    end
  end
  local visited,previous,entered,lastSpell={},nil,0,nil
  -- Per quest: the time of its own actions (the walk or ride there and the work) and the XP
  -- they produced. Trips between zones (fly, hearth) are overhead and stay unassigned.
  local perQuest,overhead={},0
  local path={}
  -- The addon leaves training to the player and marks its trainer stops done. A player who
  -- follows the card still trains: once the plan's position passes a trainer stop, the
  -- character visits it, learns the class travel spells it qualifies for and pays the
  -- planner's service time. The walk to the trainer is not modeled.
  -- (kept as the steps themselves: a stop the engine inserts moves the indexes)
  local trains,trainAt,trained={},1,0
  for j=opts.from,#list do if list[j].k=="train" then trains[#trains+1]=list[j] end end
  local function indexOf(t) for j=1,#list do if list[j]==t then return j end end end
  local function train(upto)
    local spent=0
    while trains[trainAt] and (indexOf(trains[trainAt]) or 0)<=upto do
      local j=indexOf(trains[trainAt])
      if j and not opts.nospells then
        local before=p.learned or 0
        p:apply(j)
        spent=spent+(ns.Next.SERVICE.train or 40)
        trained=trained+1
        if opts.why and (p.learned or 0)>before then print("  Trained at step "..j.." and learned a travel spell") end
      end
      trainAt=trainAt+1
    end
    return spent
  end
  local function check(i,s)
    if visited[s] then return "repeated step "..i end
    if s.k=="accept" then
      if S.LogFull() then return "quest log full" end
      if S.OnQuest(s.q) or S.IsCompleted(s.q) then return "duplicate pickup" end
      -- The game's rule, not the engine's: a giver offers the quest once the quest data's
      -- prerequisites are met (all of g, one of s) and no exclusive alternative was taken.
      -- Engine.Available also requires every quest in the plan's BeelineUnlocks, which mixes
      -- "one of" with "all of" and would stop a pickup the game offers.
      if not S.PrereqsMet(s.q) or E.Excluded(s) then
        -- Name each missing prerequisite and the engine's status for its plan steps, so a
        -- stop can be traced to the step the engine passed over.
        local pre,parts=ns.QUEST_PRE and ns.QUEST_PRE[s.q],{}
        local function describe(q)
          local where={}
          for j,t in ipairs(list) do
            if t.q==q and (t.k=="accept" or t.k=="turnin") then
              where[#where+1]=string.format("%s@%d=%s",t.k,j,(function() local v; E.ReadPass(function() v=E.Status(j) end); return v or "?" end)())
            end
          end
          return string.format("%d(%s%s %s)",q,S.IsCompleted(q) and "done" or (S.OnQuest(q) and "in log" or "missing"),
            E.ChainCut(q) and ",cut" or "",#where>0 and table.concat(where," ") or "not in plan")
        end
        for _,q in ipairs(pre and pre.g or {}) do if not S.IsCompleted(q) then parts[#parts+1]="all "..describe(q) end end
        for _,q in ipairs(pre and pre.s or {}) do parts[#parts+1]="one of "..describe(q) end
        return "unmet prerequisite"..(#parts>0 and ": "..table.concat(parts,"; ") or "")
      end
    elseif s.k=="turnin" and not S.QuestReady(s.q) then
      local entry=p.log[s.q]
      if not entry then return "hand-in without quest" end
      local pending={}
      for _,j in ipairs(E.ObjStepsOf(s.q)) do
        if not entry.byStep[list[j]].finished then
          pending[#pending+1]=j.." ("..E.Status(j)..")"
        end
      end
      return "hand-in not ready, unfinished objective steps "..table.concat(pending,", ")

    elseif s.k=="obj" and not S.OnQuest(s.q) then return "objective without quest"
    elseif s.k=="hearth" and not E.HearthUsable(i) then return "unusable hearthstone" end
  end
  print(string.format("plan=%s from=%d level=%d map=%d mode=%s difficulty=%s",opts.plan,opts.from,p.level,p.m,
    opts.baseline and "baseline" or "smart",ns.db.questDifficulty))
  for n=1,opts.steps do
    E.ReadPass(E.RefreshInner)
    E.SettleDone()
    local i=E.current
    if not i then
      if E.Capped() then result.outcome="capped"
      elseif E.planDone then
        result.outcome="exhausted"
        leftInLog()
      else block("no actionable step") end
      break
    end
    local s=list[i]
    local label=string.format("plan=%d pick=%d %s q=%s %s",E.planned or 0,i,s.k,tostring(s.q or "-"),s.name or s.dest or s.text or s.npc or "")
    -- The card holds on a quest that waits for your level (Engine.Compute's level hold): the player
    -- kills what is around them until they reach it, at the addon's own pace for the level
    -- (Engine.XpPerSec, the median zone route there).
    local needL=(s.k=="accept" or s.k=="obj") and s.q and math.max(tonumber(s.minLevel) or 0,E.TooHigh(s) or 0) or 0
    if needL>p.level then
      local from=p.level
      local gained=xp:award({k="grind",level=needL,xp=0})
      local secs=gained/E.XpPerSec(from)
      p.now=p.now+secs
      result.grind=(result.grind or 0)+secs
      result.grinds=(result.grinds or 0)+1
      if not opts.quiet then
        print(string.format("%03d L%d grind to L%d for %s: %.0fs +%d XP",n,from,needL,label,secs,gained))
      end
      result.actions=n
      if p.level>=60 then result.outcome="capped"; break end
      if opts.to and p.level>=opts.to then result.outcome="target"; break end
      goto continue
    end
    local issue=check(i,s)
    if issue then
      block(label.." / "..issue)
      if issue=="quest log full" then leftInLog() end
      break
    end
    local dest=target(s)
    if s.k=="obj" and opts.assume and not s.unknown and not E.ObjectiveFor(s) then
      warn("assuming manual objective confirmation "..label)
    end
    if s.unknown and s.k=="obj" and opts.assume then
      warn("assuming unmapped objective completed locally "..label)
    elseif not dest and (s.k=="fly" or s.k=="hearth" or s.unknown or s.k=="obj" or s.k=="accept" or s.k=="turnin") then
      block(label.." / unknown destination"); break
    end
    local mode,seconds,hearth,away=journey(s,dest)
    if not mode then block(label.." / no route"); break end
    local m=dest and dest.m or p.m
    local oldMap,oldLog,level = p.m,S.LogCount(),p.level
    if mode:find("spell",1,true) then
      if lastSpell and n-lastSpell<=4 then warn("repeated teleport "..label) end
      lastSpell=n
    end
    if m~=p.m then
      local j=nearby(i)
      if j then warn("leaving nearby step "..j.." q="..list[j].q.." "..label) end
      if m==previous and n-entered<=4 then warn("quick return "..previous.." -> "..p.m.." -> "..m.." "..label) end
      previous,entered=p.m,n
      result.changes=result.changes+1
    end
    local before={m=p.m,x=p.x,y=p.y}
    if dest and not p:move(dest) then block(label.." / map has no geometry"); break end
    if opts.order then
      path[#path+1]={act=n,k=s.k,q=s.q,m=p.m,x=p.x,y=p.y,from=before,level=level,log=oldLog,
        speed=T.Speed(),trip=(s.k=="fly" or s.k=="hearth" or before.m~=p.m)}
    end
    if hearth then p.readyAt=p.now+ns.HearthDuration() end
    if opts.travel and not opts.baseline then
      local first=ns.Next.res and ns.Next.res.first
      if first and first.field and first.step==i then objectives=objectives+1 end
      if first and first.hub and first.step==i then
        if s.k=="accept" then pickups=pickups+1 else handins=handins+1 end
      end
    end
    p:apply(i)
    if opts.travel then peak=math.max(peak,S.LogCount()) end
    local missing=xp.missing
    local gained=xp:award(s)
    if opts.why and missing~=xp.missing then print("  No bundled XP reward for quest "..s.q) end
    local noReward=missing~=xp.missing
    local work=s.work or ns.Next.SERVICE[s.k] or 5
    if s.k=="grind" then work=gained/E.XpPerSec(level) end
    -- --jitter SEED: each step's work varies by up to 5% either way, the same for a seed every run.
    -- A route's later choices hang on small time differences (the hearth's cooldown, which stop is
    -- nearer at the moment), so one run is one draw: compare changes across several seeds.
    if opts.jitter then
      local h=math.sin(i*12.9898+opts.jitter*78.233)*43758.5453
      work=work*(1+0.05*(2*(h-math.floor(h))-1))
    end
    work=work+train(math.max(i,E.planned or 0))
    p.now=p.now+seconds+work
    if not opts.quiet then
      print(string.format("%03d L%d log=%d %s -> %s %s %.0fs %s +%d XP (%.0f XP/h)",n,level,oldLog,
        ns.Util.ZoneEN(oldMap),ns.Util.ZoneEN(m),mode,seconds,label,gained,xp:rate()))
    end
    visited[s]=true -- (by the step itself: a stop the engine inserts, a flight path close by, moves the indexes)
    transit=transit+(away or 0)
    if s.q and s.q>0 and s.k~="fly" and s.k~="hearth" then
      local e=perQuest[s.q]
      if not e then e={q=s.q,name=s.name or "",time=0,xp=0,steps=0,level=level,zone=ns.Util.ZoneEN(m)}; perQuest[s.q]=e end
      e.time=e.time+seconds+work; e.xp=e.xp+gained; e.steps=e.steps+1
      if noReward then e.noReward=true end
    else
      overhead=overhead+seconds+work
    end
    -- Follow the quest log check: abandon what the gray rule takes off the route (Engine.GrayDrop,
    -- "Gray, and nothing after it is worth XP"). Kept, such a quest holds a log slot for good.
    if not opts.keepgray then
      local drop={}
      E.ReadPass(function()
        for _,q in S.LogQuests() do if E.GrayDrop(q,p.level)==true then drop[#drop+1]=q end end
      end)
      for _,q in ipairs(drop) do
        if opts.why then print(string.format("  Abandoned gray quest %d%s",q,S.QuestReady(q) and " (ready)" or "")) end
        p.log[q]=nil
        result.abandoned=(result.abandoned or 0)+1
        if S.QuestReady(q) then result.abandonedReady=(result.abandonedReady or 0)+1 end
      end
    end
    result.travel=result.travel+seconds
    if opts.travel then
      if oldMap==m then sameMap=sameMap+seconds end
      if seconds>0 and (#longest<5 or seconds>longest[5].seconds) then
        local rank=1
        while longest[rank] and longest[rank].seconds>=seconds do rank=rank+1 end
        table.insert(longest,rank,{seconds=seconds,from=oldMap,to=m,mode=mode,pick=i,action=n})
        longest[6]=nil
      end
    end
    result.actions=n
    if level~=p.level then
      local rate,elapsed=xp:rate()
      result.levels[p.level]={xph=rate,elapsed=elapsed}
      if opts.splits then
        print(string.format("Reached L%d after %.2fh, cumulative %.0f XP/h, travel %.2fh",
          p.level,elapsed/3600,rate,result.travel/3600))
      end
    end
    if p.level>=60 then result.outcome="capped"; break end
    if opts.to and p.level>=opts.to then result.outcome="target"; break end
    ::continue::
  end
  if opts.travel then
    print(string.format("Travel weight=%g same_map=%.0fs cross_map=%.0fs transit=%.0fs other=%.0fs",
      T.AFK_WEIGHT,sameMap,result.travel-sameMap,transit,result.travel-transit))
    print(string.format("Hub overrides pickups=%d handins=%d peak_log=%d/%d",pickups,handins,peak,S.MaxLog()))
    print(string.format("Objective overrides=%d",objectives))
    print(string.format("Trainer visits=%d travel_spells=%d",trained,p.learned or 0))
    print(string.format("Abandoned gray quests=%d ready=%d",result.abandoned or 0,result.abandonedReady or 0))
    for rank,t in ipairs(longest) do
      print(string.format("Trip %d %.0fs action=%d pick=%d %s -> %s %s",rank,t.seconds,t.action,t.pick,
        ns.Util.ZoneEN(t.from),ns.Util.ZoneEN(t.to),t.mode))
    end
  end
  if result.grinds then print(string.format("Grind to a waiting quest's level: %d times, %.2fh",result.grinds,result.grind/3600)) end
  print(string.format("result=%s actions=%d travel=%.0fs map_changes=%d warnings=%d level=%d log=%d",
    result.blocked and "blocked" or result.outcome or "limit",result.actions,result.travel,
    result.changes,result.warnings,p.level,S.LogCount()))
  result.xph,result.elapsed=xp:rate()
  result.perQuest,result.overhead=perQuest,overhead
  if opts.order then
    local o=dofile("tools/simulator/order.lua").Analyse(ns,path,opts.cap,0)
    print(string.format("Order: %d in-zone stretches, walking %.1fh; a better order within them saves up to %.1fh (%.1f%% of elapsed)",
      o.stretches,o.walk/3600,o.saved/3600,100*o.saved/result.elapsed))
    for k=1,math.min(8,#o.best) do
      local b=o.best[k]
      print(string.format("Stretch from action %d L%d %s: %d stops, walk %.0fs, saves %.0fs",b.first,b.level,ns.Util.ZoneEN(b.m),b.n,b.orig,b.saved))
    end
  end
  if opts.quests then
    -- Quests whose own time pays least, against the run's average rate. Their XP is still
    -- needed to reach 60 unless something better replaces it: test a skip with --skip.
    local rows={}
    for _,e in pairs(perQuest) do if e.time>=60 then rows[#rows+1]=e end end
    table.sort(rows,function(a,b) return a.xp/a.time<b.xp/b.time end)
    local avg=result.xph
    local slow,slowXp=0,0
    for _,e in ipairs(rows) do if e.xp*3600/e.time<0.5*avg then slow=slow+e.time; slowXp=slowXp+e.xp end end
    print(string.format("Quests: %d timed, overhead (trips) %.1fh; under half the average rate: %.1fh for %d XP",
      #rows,overhead/3600,slow/3600,slowXp))
    for n=1,math.min(opts.quests,#rows) do
      local e=rows[n]
      print(string.format("Q %6d %5.0f XP/h %5.0fs %6d XP L%-2d %-20s | %s%s",e.q,e.xp*3600/e.time,e.time,e.xp,e.level,e.zone,e.name,
        e.noReward and " (no reward data)" or ""))
    end
  end
  result.level=p.level
  print(string.format("XP=%d quest=%d kills=%d ambient=%d grind=%d missing_rewards=%d elapsed=%.0fs work=%.0fs XP/h=%.0f",
    xp.gained,xp.quest,xp.kills,xp.ambient,xp.grind,xp.missing,result.elapsed,result.elapsed-result.travel,result.xph))
  local ref,hours=XP.reference(ns,BeelineData)
  if ref and startLevel==1 and opts.from==1 and (opts.xp or 0)==0 and result.outcome=="capped" then
    print(string.format("1-60 plan=%.1fh (%.0f XP/h) simulated=%.2fh difference=%+.1f%% XP/h",
      hours,ref,result.elapsed/3600,100*(result.xph/ref-1)))
    -- The published figure follows the planner's convention: flights and boats count at 35%
    -- (the player is AFK), and it is the race's trunk, without class side trips. Shown as a
    -- second measure; elapsed time stays the simulator's own.
    local afk=(result.elapsed-0.65*transit)/3600
    print(string.format("1-60 planner_convention transit_at_35%%=%.2fh (%.0f XP/h) difference=%+.1f%% XP/h",
      afk,xp.gained/afk,100*(hours/afk-1)))
    result.afkHours=afk
    local model,at=XP.stepModel(ns,list)
    if model then
      print(string.format("1-60 step_model=%.1fh at_step=%d (%.0f XP/h) simulated_vs_step_model=%+.1f%% XP/h",
        model,at,result.xph*result.elapsed/3600/model,100*(model*3600/result.elapsed-1)))
      result.stepModel=model
    end
  end
  return result
end
