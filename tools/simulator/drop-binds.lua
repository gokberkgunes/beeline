-- Take inn binds the simulator finds not worth their walk off the built-in plans. Run from the repository root:
--   luajit tools/simulator/drop-binds.lua [--dry] [Plan.lua...]   (default: every addon/Beeline_Starter_*/Plan.lua)
-- A bind step of the main route goes when its innkeeper and the plan's level there (the last level a step before it
-- names) match a rule of the plan's faction below. The step's text is removed; nothing else in the plan changes. A
-- hearth step that needed it is passed by the card as before (the hearthstone isn't bound there).
--
-- The rules come from tools/simulator/binds.lua (each bind dropped alone, then greedily, every set averaged over 4
-- --jitter seeds, the result checked on 4 others), on the faction trunks the races share from about level 22:
--   orc-warrior:   92.51 h with every bind -> 91.04 h with these 10 dropped (held-out seeds)
--   human-warrior: 89.15 h -> 88.58 h with these 4 dropped
local RULES = {
  horde = {
    { "Innkeeper Jayka", 22 },            -- Stonetalon Mountains
    { "Innkeeper Shay", 24 },             -- Hillsbrad Foothills
    { "Innkeeper Kaylisk", 26 },          -- Ashenvale
    { "Innkeeper Abeqwa", 27 },           -- Thousand Needles
    { "Innkeeper Byula", 29 },            -- The Barrens
    { "Innkeeper Adegwa", 31 },           -- Arathi Highlands
    { "Innkeeper Adegwa", 35 },           -- Arathi Highlands
    { "Innkeeper Sikewa", 38 },           -- Desolace (39 on some plans)
    { "Innkeeper Greul", 41 },            -- Feralas, the first visit
    { "Innkeeper Byula", 59 },            -- The Barrens, the last
  },
  alliance = {
    { "Innkeeper Lyshaerya", 44 },        -- Desolace
    { "Berdun Cliffbrew", 49 },           -- Azshara
    { "Berdun Cliffbrew", 55 },           -- Azshara
    { "Sebelia", 58 },                    -- Mount Hyjal
  },
}
local TOLERANCE = 1 -- levels either way: plans of a faction reach a trunk bind a level apart
local HORDE = { orc = true, troll = true, tauren = true, undead = true, skybornehorde = true }

local dry = false
local files = {}
for _, a in ipairs(arg) do if a == "--dry" then dry = true else files[#files + 1] = a end end
if #files == 0 then
  local h = io.popen("ls addon/Beeline_Starter_*/Plan.lua")
  for f in h:lines() do files[#files + 1] = f end
  h:close()
end

local total = 0
for _, path in ipairs(files) do
  local key = path:match("Beeline_Starter_([%w_]+)/")
  local race, class = key:match("^(%w+)_(%w+)$")
  local plan = race .. "-" .. class
  local rules = HORDE[race] and RULES.horde or RULES.alliance
  BeelineStarter, BeelineRoutes = {}, nil
  dofile(path)
  BeelineStarter[plan]()
  -- the main route's bind steps to drop, by their id
  local drop, names = {}, {}
  local L = 1
  for _, s in ipairs(BeelineRoutes[1].steps) do
    if tonumber(s.lvl) then L = tonumber(s.lvl) end
    if s.k == "bind" and s.npc and s.id then
      for _, r in ipairs(rules) do
        if s.npc == r[1] and math.abs(L - r[2]) <= TOLERANCE then
          drop[s.id] = s.npc
          names[#names + 1] = string.format("%s@%d", s.npc:gsub("^Innkeeper ", ""), L)
          break
        end
      end
    end
  end
  local f = assert(io.open(path)); local text = f:read("a"); f:close()
  -- (each one by its innkeeper and id, the first in the file: the main route is the file's first route, and the zone
  -- routes after it number their own steps from 1)
  local removed = 0
  for id, npc in pairs(drop) do
    -- (a step can hold a table of its own - g = { ... } - so each candidate is read as a balanced { ... })
    local head = '{ k = "bind", npc = "' .. npc .. '"'
    local a, b
    local from = 1
    while true do
      local s = text:find(head, from, true)
      if not s then break end
      local step = text:match("^%b{}", s)
      if step and step:find(", id = " .. id .. "[, ]") then
        a, b = s, s + #step - 1
        if text:sub(b + 1, b + 1) == "," then b = b + 1 end
        break
      end
      from = s + 1
    end
    if a then
      -- (the line it stood on goes too when nothing else is on it)
      local ls = text:sub(1, a - 1):match("()\n[ \t]*$")
      local le = text:sub(b + 1):match("^[ \t]*\n()")
      if ls and le then text = text:sub(1, ls) .. text:sub(b + le) else text = text:sub(1, a - 1) .. text:sub(b + 1) end
      removed = removed + 1
    end
  end
  total = total + removed
  print(string.format("%-28s drop %2d binds: %s", plan, removed, table.concat(names, " ")))
  if not dry and removed > 0 then
    f = assert(io.open(path, "w")); f:write(text); f:close()
  end
end
print(string.format("%s %d bind steps", dry and "would drop" or "dropped", total))
