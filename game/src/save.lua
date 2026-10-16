-- Garden progress persistence. Elements are stored by name so saves survive vocabulary rebuilds.
local config = require("src.config")

local Save = {}

local function split(line)
  local out = {}
  for field in (line .. "\t"):gmatch("([^\t]*)\t") do out[#out + 1] = field end
  return out
end

local function fileFor(hard) return hard and config.hard_save_file or config.save_file end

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
  for _, id in ipairs(state.recent or {}) do
    lines[#lines + 1] = "W\t" .. brain:name(id)
  end
  local q = state.quest
  if q then
    lines[#lines + 1] = table.concat({ "Q", brain:name(q.target), q.par, q.crosses, q.done and "1" or "0" }, "\t")
  end
  lines[#lines + 1] = "N\t" .. (state.questsDone or 0)
  lines[#lines + 1] = "M\t" .. (state.muted and "1" or "0")
  lines[#lines + 1] = "S\t" .. (state.sort or "time")
  return love.filesystem.write(fileFor(state.hard), table.concat(lines, "\n") .. "\n")
end

-- Reads the normal garden, or the hard-mode garden when `hard` is set.
function Save.read(brain, hard)
  local state = { discovered = {}, recipes = {}, firstFrom = {}, items = {}, recent = {}, muted = false,
    sort = "time", questsDone = 0, hard = hard or nil }
  local file = fileFor(hard)
  if not love.filesystem.getInfo(file) then return nil end
  local seen, inWindow = {}, {}
  for line in love.filesystem.lines(file) do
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
    elseif tag == "W" then
      local id = brain:find(f[2] or "")
      if id and not inWindow[id] then
        inWindow[id] = true
        state.recent[#state.recent + 1] = id
      end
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

function Save.erase(hard)
  love.filesystem.remove(fileFor(hard))
end

-- Which garden (normal or hard) was played last.
function Save.readHard()
  return (love.filesystem.read(config.mode_file) or ""):match("^hard") ~= nil
end

function Save.writeHard(hard)
  if hard then
    love.filesystem.write(config.mode_file, "hard\n")
  else
    love.filesystem.remove(config.mode_file)
  end
end

return Save
