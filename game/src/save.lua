-- Garden progress persistence. Elements are stored by name so saves survive vocabulary rebuilds.
local config = require("src.config")
local Storage = require("src.storage")

local Save = {}

local function split(line)
  local out = {}
  for field in (line .. "\t"):gmatch("([^\t]*)\t") do out[#out + 1] = field end
  return out
end

local function fileFor(hard, anti)
  if anti then return hard and config.anti_hard_save_file or config.anti_save_file end
  return hard and config.hard_save_file or config.save_file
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
  return Storage.write(fileFor(state.hard, state.anti), table.concat(lines, "\n") .. "\n")
end

-- Each combination of hard and anti flags has its own garden.
function Save.read(brain, hard, anti)
  local state = { discovered = {}, recipes = {}, firstFrom = {}, items = {}, recent = {}, muted = false,
    sort = "time", questsDone = 0, hard = hard or nil, anti = anti or nil }
  local file = fileFor(hard, anti)
  local data, err, recovered = Storage.read(file)
  if not data then return nil, err end
  if not data:match("^V\t1\n") then return nil, "unsupported garden format: " .. file end
  local seen, inWindow = {}, {}
  local function finite(n) return n and n == n and math.abs(n) < math.huge end
  for line in data:gmatch("[^\n]+") do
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
      if not finite(x) or not finite(y) then return nil, "invalid bloom coordinates: " .. file end
      if id and finite(x) and finite(y) then state.items[#state.items + 1] = { id = id, x = x, y = y } end
    elseif tag == "W" then
      local id = brain:find(f[2] or "")
      if id and not inWindow[id] then
        inWindow[id] = true
        state.recent[#state.recent + 1] = id
      end
    elseif tag == "Q" then
      local id, par, crosses = brain:find(f[2] or ""), tonumber(f[3]), tonumber(f[4])
      if not finite(par) or not finite(crosses) or par < 1 or crosses < 0
          or par % 1 ~= 0 or crosses % 1 ~= 0 then return nil, "invalid quest counts: " .. file end
      if id and finite(par) and finite(crosses) and par >= 1 and crosses >= 0 then
        state.quest = { target = id, par = par, crosses = crosses, done = f[5] == "1" }
      end
    elseif tag == "N" then
      local n = tonumber(f[2])
      if not finite(n) or n < 0 or n % 1 ~= 0 then return nil, "invalid completed quest count: " .. file end
      if finite(n) and n >= 0 then state.questsDone = math.floor(n) end
    elseif tag == "M" then
      state.muted = f[2] == "1"
    elseif tag == "S" then
      state.sort = (f[2] == "name") and "name" or "time"
    end
  end
  return state, nil, recovered
end

function Save.erase(hard, anti)
  return Storage.erase(fileFor(hard, anti))
end

function Save.readMode()
  local data, err = Storage.read(config.mode_file)
  if err then return nil, err end
  if not data then return { hard = false, anti = false } end
  if data == "hard\n" then return { hard = true, anti = false } end
  if data == "anti\n" then return { hard = false, anti = true } end
  if data == "anti-hard\n" then return { hard = true, anti = true } end
  return nil, "unsupported garden mode: " .. config.mode_file
end

function Save.writeMode(hard, anti)
  if anti then return Storage.write(config.mode_file, hard and "anti-hard\n" or "anti\n") end
  if hard then
    return Storage.write(config.mode_file, "hard\n")
  else
    return Storage.erase(config.mode_file)
  end
end

return Save
