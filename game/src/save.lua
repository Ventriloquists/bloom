-- Garden progress persistence. Elements are stored by name so saves survive vocabulary rebuilds.
local config = require("src.config")

local Save = {}

local function split(line)
  local out = {}
  for field in (line .. "\t"):gmatch("([^\t]*)\t") do out[#out + 1] = field end
  return out
end

function Save.write(state, brain)
  local lines = { "V\t1" }
  for _, id in ipairs(state.discovered) do
    lines[#lines + 1] = "D\t" .. brain:name(id)
  end
  for key, r in pairs(state.recipes) do
    local a, b = key:match("^(%d+):(%d+)$")
    lines[#lines + 1] = table.concat({ "R", brain:name(tonumber(a)), brain:name(tonumber(b)), brain:name(r) }, "\t")
  end
  for id, from in pairs(state.firstFrom) do
    lines[#lines + 1] = table.concat({ "F", brain:name(id), brain:name(from[1]), brain:name(from[2]) }, "\t")
  end
  for _, item in ipairs(state.items or {}) do
    lines[#lines + 1] = string.format("C\t%s\t%.1f\t%.1f", brain:name(item.id), item.x, item.y)
  end
  local q = state.quest
  if q then
    lines[#lines + 1] = table.concat({ "Q", brain:name(q.target), q.par, q.crosses, q.done and "1" or "0" }, "\t")
  end
  lines[#lines + 1] = "N\t" .. (state.questsDone or 0)
  lines[#lines + 1] = "M\t" .. (state.muted and "1" or "0")
  lines[#lines + 1] = "S\t" .. (state.sort or "time")
  return love.filesystem.write(config.save_file, table.concat(lines, "\n") .. "\n")
end

function Save.read(brain)
  local state = { discovered = {}, recipes = {}, firstFrom = {}, items = {}, muted = false, sort = "time", questsDone = 0 }
  if not love.filesystem.getInfo(config.save_file) then return nil end
  local seen = {}
  for line in love.filesystem.lines(config.save_file) do
    local f = split(line)
    local tag = f[1]
    if tag == "D" then
      local id = brain:find(f[2] or "")
      if id and not seen[id] then
        seen[id] = true
        state.discovered[#state.discovered + 1] = id
      end
    elseif tag == "R" then
      local a, b, r = brain:find(f[2] or ""), brain:find(f[3] or ""), brain:find(f[4] or "")
      if a and b and r then state.recipes[brain.key(a, b)] = r end
    elseif tag == "F" then
      local id, a, b = brain:find(f[2] or ""), brain:find(f[3] or ""), brain:find(f[4] or "")
      if id and a and b then state.firstFrom[id] = { a, b } end
    elseif tag == "C" then
      local id, x, y = brain:find(f[2] or ""), tonumber(f[3]), tonumber(f[4])
      if id and x and y then state.items[#state.items + 1] = { id = id, x = x, y = y } end
    elseif tag == "Q" then
      local id, par, crosses = brain:find(f[2] or ""), tonumber(f[3]), tonumber(f[4])
      if id and par and crosses then
        state.quest = { target = id, par = par, crosses = crosses, done = f[5] == "1" }
      end
    elseif tag == "N" then
      state.questsDone = tonumber(f[2]) or 0
    elseif tag == "M" then
      state.muted = f[2] == "1"
    elseif tag == "S" then
      state.sort = (f[2] == "name") and "name" or "time"
    end
  end
  return state
end

function Save.erase()
  love.filesystem.remove(config.save_file)
end

return Save
