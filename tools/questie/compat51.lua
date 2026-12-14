-- Run QuestieDB's Lua 5.1 tooling on Lua 5.4: LuaJIT cannot load the Forever NPC table (65,536-constant limit).
_VERSION = "Lua 5.1"
loadstring = loadstring or load
unpack = unpack or table.unpack
function setfenv(fn, env)
  local i = 1
  while true do
    local name = debug.getupvalue(fn, i)
    if name == "_ENV" then debug.upvaluejoin(fn, i, function() return env end, 1); break
    elseif not name then break end
    i = i + 1
  end
  return fn
end
function getfenv(fn)
  if type(fn) ~= "function" then return _G end
  local i = 1
  while true do
    local name, v = debug.getupvalue(fn, i)
    if name == "_ENV" then return v elseif not name then return _G end
    i = i + 1
  end
end
