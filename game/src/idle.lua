-- Pollen drift: ripe blooms in the garden cross with close neighbours by themselves and earn
-- nectar, which buys faster ripening or a quest hint. Rules only; game.lua does the rest.
local config = require("src.config")

local Idle = {}

-- Normal mode only, once the garden has enough discoveries.
function Idle.unlocked(garden)
  return not garden.hard and #garden.discovered >= config.idle.unlock
end

-- Seconds for a freshly planted bloom to ripen at the garden's speed level.
function Idle.ripenTime(speed)
  return config.idle.ripen_time * config.idle.speed_factor ^ (speed or 0)
end

-- Upgrades bought with nectar, in panel order; the garden keeps each one's level under its name.
Idle.upgrades = { "speed", "spread", "yield", "chain", "shuffle" }

-- Nectar for the next level of upgrade `key`, or nil once its last level is bought.
function Idle.cost(key, level)
  return config.idle[key .. "_costs"][(level or 0) + 1]
end

function Idle.maxLevel(key)
  return #config.idle[key .. "_costs"]
end

-- How many ripe neighbours one ripe bloom pollinates at once.
function Idle.neighbours(spread)
  return 1 + (spread or 0)
end

-- Distance between the edges of two chips (0 when they overlap).
function Idle.gap(a, b)
  local dx = math.max(0, math.abs(a.x - b.x) - (a.w + b.w) / 2)
  local dy = math.max(0, math.abs(a.y - b.y) - (a.h + b.h) / 2)
  return math.sqrt(dx * dx + dy * dy)
end

-- Up to `limit` ripe, free chips within reach of `a`, closest first, whose pair with it is
-- untried and not already drifting (`busy[key]`); two copies of one bloom count once.
-- `free(item)` says whether a chip can take part right now.
function Idle.partners(a, items, recipes, key, busy, free, limit)
  local found = {}
  for _, b in ipairs(items) do
    if b ~= a and b.ripe >= 1 and free(b) then
      local k = key(a.id, b.id)
      local g = Idle.gap(a, b)
      if g <= config.idle.reach and not recipes[k] and not busy[k] then
        found[#found + 1] = { item = b, gap = g, key = k }
      end
    end
  end
  table.sort(found, function(x, y) return x.gap < y.gap end)
  local out, seen = {}, {}
  for _, f in ipairs(found) do
    if #out >= limit then break end
    if not seen[f.key] then
      seen[f.key] = true
      out[#out + 1] = f.item
    end
  end
  return out
end

-- The garden has stalled when it holds at least two chips, all of them ripe and free, no pair
-- within reach is untried, yet some pair further apart is (so moving chips can help).
function Idle.stalled(items, recipes, key, free)
  if #items < 2 then return false end
  for _, a in ipairs(items) do
    if a.ripe < 1 or not free(a) then return false end
  end
  local farUntried = false
  for i, a in ipairs(items) do
    if #Idle.partners(a, items, recipes, key, {}, free, 1) > 0 then return false end
    for j = i + 1, #items do
      if not recipes[key(a.id, items[j].id)] then farUntried = true end
    end
  end
  return farUntried
end

-- Swaps the chips' places at random (Fisher-Yates over their positions); returns the new
-- positions in item order.
function Idle.shuffle(items, rand)
  local spots = {}
  for i, it in ipairs(items) do spots[i] = { it.x, it.y } end
  for i = #spots, 2, -1 do
    local j = rand(i)
    spots[i], spots[j] = spots[j], spots[i]
  end
  return spots
end

-- The next cross of the quest's recipe chain that grows something not yet known, if the chain
-- still holds from the current garden: { a, b, result }. Returns nil when the trail went cold
-- (a recipe tried since the quest began now grows something else).
function Idle.hintStep(brain, garden, chain)
  if not chain then return nil end
  local made = {}
  local function isKnown(w) return garden.known[w] or made[w] end
  for _, step in ipairs(chain) do
    local a, b, r = step[1], step[2], step[3]
    if not garden.known[r] then
      if not isKnown(a) or not isKnown(b) then return nil end
      local got = garden.recipes[brain.key(a, b)] or brain:combine(a, b, isKnown)
      return got == r and step or nil
    end
  end
  return nil
end

return Idle
