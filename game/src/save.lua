-- Garden progress persistence. Elements are stored by name so saves survive vocabulary rebuilds.
local config = require("src.config")
local Storage = require("src.storage")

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
    lines[#lines + 1] = string.format("C\t%s\t%.1f\t%.1f\t%.3f", brain:name(item.id), item.x, item.y, item.ripe or 0)
  end
  for _, id in ipairs(state.recent or {}) do
    lines[#lines + 1] = "W\t" .. brain:name(id)
  end
  local q = state.quest
  if q then
    lines[#lines + 1] = table.concat({ "Q", brain:name(q.target), q.par, q.crosses, q.done and "1" or "0" }, "\t")
    if q.hint then
      lines[#lines + 1] = table.concat({ "H", brain:name(q.hint[1]), brain:name(q.hint[2]), brain:name(q.hint[3]) }, "\t")
    end
    -- The quest's recipe chain, in order, so hints still work after a reload.
    for _, step in ipairs(state.questChain or {}) do
      lines[#lines + 1] = table.concat({ "K", brain:name(step[1]), brain:name(step[2]), brain:name(step[3]) }, "\t")
    end
  end
  -- Pollen drift: nectar, speed level, unlock announced, then the later upgrades' levels.
  lines[#lines + 1] = table.concat({ "P", state.nectar or 0, state.speed or 0, state.idleAnnounced and "1" or "0",
    state.spread or 0, state.chain or 0, state.shuffle or 0, state.yield or 0 }, "\t")
  lines[#lines + 1] = "N\t" .. (state.questsDone or 0)
  lines[#lines + 1] = "M\t" .. (state.muted and "1" or "0")
  lines[#lines + 1] = "S\t" .. (state.sort or "time")
  return Storage.write(fileFor(state.hard), table.concat(lines, "\n") .. "\n")
end

-- Reads the normal garden, or the hard-mode garden when `hard` is set.
function Save.read(brain, hard)
  local state = { discovered = {}, recipes = {}, firstFrom = {}, items = {}, recent = {}, muted = false,
    sort = "time", questsDone = 0, hard = hard or nil, nectar = 0, speed = 0, spread = 0, chain = 0, shuffle = 0, yield = 0 }
  local hint, chain, chainOk = nil, {}, true
  local file = fileFor(hard)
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
      -- Ripeness is optional (older saves) and clamped to 0..1.
      local ripe = tonumber(f[5])
      ripe = finite(ripe) and math.max(0, math.min(1, ripe)) or 0
      if id and finite(x) and finite(y) then state.items[#state.items + 1] = { id = id, x = x, y = y, ripe = ripe } end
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
    elseif tag == "P" then
      local nectar, speed = tonumber(f[2]), tonumber(f[3])
      if not finite(nectar) or not finite(speed) or nectar < 0 or speed < 0
          or nectar % 1 ~= 0 or speed % 1 ~= 0 then return nil, "invalid nectar: " .. file end
      state.nectar = nectar
      state.speed = math.min(speed, #config.idle.speed_costs)
      state.idleAnnounced = f[4] == "1"
      -- Later upgrade levels are optional, so earlier pollen drift saves still load.
      for i, key in ipairs({ "spread", "chain", "shuffle", "yield" }) do
        local level = tonumber(f[4 + i] or "0")
        if not finite(level) or level < 0 or level % 1 ~= 0 then return nil, "invalid upgrade level: " .. file end
        state[key] = math.min(level, #config.idle[key .. "_costs"])
      end
    elseif tag == "H" then
      local a, b, r = brain:find(f[2] or ""), brain:find(f[3] or ""), brain:find(f[4] or "")
      if a and b and r then hint = { a, b, r } end
    elseif tag == "K" then
      local a, b, r = brain:find(f[2] or ""), brain:find(f[3] or ""), brain:find(f[4] or "")
      -- A step lost to a vocabulary rebuild breaks the chain; hints then report a cold trail.
      if a and b and r then chain[#chain + 1] = { a, b, r } else chainOk = false end
    elseif tag == "M" then
      state.muted = f[2] == "1"
    elseif tag == "S" then
      state.sort = (f[2] == "name") and "name" or "time"
    end
  end
  if state.quest then
    state.quest.hint = hint
    state.questChain = (chainOk and #chain > 0) and chain or nil
  end
  return state, nil, recovered
end

function Save.erase(hard)
  return Storage.erase(fileFor(hard))
end

-- Which garden (normal or hard) was played last.
function Save.readHard()
  local data, err = Storage.read(config.mode_file)
  if err then return nil, err end
  return data == "hard\n"
end

function Save.writeHard(hard)
  if hard then
    return Storage.write(config.mode_file, "hard\n")
  else
    return Storage.erase(config.mode_file)
  end
end

return Save
