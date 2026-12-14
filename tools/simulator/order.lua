-- How much walking a better order inside each zone visit could save: an upper bound for the
-- live solver's ordering. A stretch is a run of consecutive actions on one map with no trip
-- (fly, hearth) between them. Each stretch is re-sequenced offline by or-opt (move one stop
-- elsewhere while that shortens the walk), keeping:
--   - a quest's own steps in the order they were done (pickup, objectives, hand-in);
--   - a pickup after the hand-in of any prerequisite handed in within the stretch (QUEST_PRE);
--   - the quest log within its cap at every point;
--   - the stretch's last stop last (it is where the next trip starts).
-- Distances use Travel.WalkYd, priced at the speed the character had at that action.
-- Work and service times are unchanged, so the saving is walking time only.
local Order = {}

local function cost(seq, D, startD)
  local c = startD[seq[1]]
  for n = 2, #seq do c = c + D[seq[n - 1]][seq[n]] end
  return c
end

function Order.Analyse(ns, path, cap, startLog)
  local T = ns.Travel
  local stretches, cur = {}, nil
  for n, a in ipairs(path) do
    if a.trip or not cur or a.m ~= cur.m then
      cur = nil
      if not a.trip then cur = { m = a.m, from = a.from, items = {}, log = a.log } ; stretches[#stretches + 1] = cur end
    end
    if cur and not a.trip then cur.items[#cur.items + 1] = a end
  end
  local total, saved, count = 0, 0, 0
  local best = {}
  for _, st in ipairs(stretches) do
    local items = st.items
    local n = #items
    if n >= 3 then
      -- distances in seconds, at the speed of the action arriving at each stop
      local D, startD = {}, {}
      for a = 1, n do
        D[a] = {}
        startD[a] = (T.WalkYd(st.from, items[a]) or math.huge) / items[a].speed
        for b = 1, n do D[a][b] = a == b and 0 or (T.WalkYd(items[a], items[b]) or math.huge) / items[b].speed end
      end
      -- precedence: before[b] = set of items that must come before b
      local before = {}
      local lastOfQuest, turninAt = {}, {}
      for b = 1, n do
        before[b] = {}
        local it = items[b]
        if it.q and lastOfQuest[it.q] then before[b][lastOfQuest[it.q]] = true end
        if it.q then lastOfQuest[it.q] = b end
        if it.k == "turnin" then turninAt[it.q] = b end
      end
      for b = 1, n do
        local it = items[b]
        if it.k == "accept" then
          local pre = ns.QUEST_PRE and ns.QUEST_PRE[it.q]
          for _, list in ipairs({ pre and pre.g or {}, pre and pre.s or {} }) do
            for _, p in ipairs(list) do if turninAt[p] and turninAt[p] < b then before[b][turninAt[p]] = true end end
          end
        end
      end
      local function valid(seq)
        local pos = {}
        for k, v in ipairs(seq) do pos[v] = k end
        if seq[#seq] ~= n then return false end
        for b = 1, n do for a in pairs(before[b]) do if pos[a] > pos[b] then return false end end end
        local log = st.log
        for _, v in ipairs(seq) do
          local k = items[v].k
          if k == "accept" then log = log + 1; if log > cap then return false end
          elseif k == "turnin" then log = log - 1 end
        end
        return true
      end
      local seq = {}
      for a = 1, n do seq[a] = a end
      local orig = cost(seq, D, startD)
      local c = orig
      local improved = true
      local passes = 0
      while improved and passes < 50 do
        improved, passes = false, passes + 1
        for from = 1, n - 1 do
          for to = 1, n - 1 do
            if to ~= from then
              local trial = {}
              for k = 1, n do trial[k] = seq[k] end
              local v = table.remove(trial, from)
              table.insert(trial, to, v)
              local tc = cost(trial, D, startD)
              if tc < c - 0.5 and valid(trial) then seq, c, improved = trial, tc, true end
            end
          end
        end
      end
      if orig < math.huge and c < math.huge then
        total, saved, count = total + orig, saved + (orig - c), count + 1
        best[#best + 1] = { saved = orig - c, orig = orig, n = n, m = st.m, first = items[1].act, level = items[1].level }
      end
    end
  end
  table.sort(best, function(a, b) return a.saved > b.saved end)
  return { stretches = count, walk = total, saved = saved, best = best }
end

return Order
