-- Quests: grow a randomly chosen target bloom. Targets come from a hidden random walk over the
-- player's garden; the target's own recipe chain is then replayed on its own, proving the target
-- is reachable from the garden as it was when the quest began.
local config = require("src.config")
local Recent = require("src.recent")

local Quest = {}

-- Walks and verification share the live crafting rules, including cached recipes and rescue.
local function simulation(brain, garden)
  local made, pool = {}, {}
  local recipes = setmetatable({}, { __index = garden.recipes })
  local window = garden.hard and config.hard.window
  local function isKnown(w) return garden.known[w] or made[w] end
  for i, id in ipairs(window and garden.recent or garden.discovered) do pool[i] = id end
  local count = #garden.discovered
  local untried = count * (count + 1) / 2
  if window then
    untried = Recent.untried(pool, recipes, brain.key)
  else
    for key in pairs(garden.recipes) do
      local a, b = key:match("^(%d+):(%d+)$")
      if a and isKnown(tonumber(a)) and isKnown(tonumber(b)) then untried = untried - 1 end
    end
  end
  local function cross(a, b)
    if not isKnown(a) or not isKnown(b) then return nil end
    if window and not (Recent.has(pool, a) and Recent.has(pool, b)) then return nil end
    local key = brain.key(a, b)
    local r = recipes[key]
    if not r then
      r = brain:combine(a, b, isKnown, untried == 1 and count < brain.count, garden.anti)
      recipes[key] = r
      untried = untried - 1
    end
    local fresh = not isKnown(r)
    if fresh then
      made[r], count = true, count + 1
      if not window then
        pool[#pool + 1] = r
        untried = untried + count
        for _, other in ipairs(pool) do
          if recipes[brain.key(r, other)] then untried = untried - 1 end
        end
      end
    end
    if window then
      Recent.touch(pool, r, window)
      untried = Recent.untried(pool, recipes, brain.key)
    end
    return r, fresh
  end
  return pool, cross
end

-- Random crosses from the garden, mostly building on what the walk just found. `found(r, from)`
-- is called for each newly found word; returning true ends the walk early. In hard mode the
-- walk only crosses blooms in its own copy of the recent window, which slides as it grows.
local function walk(brain, garden, opts, found)
  local window = garden.hard and config.hard.window
  local pool, cross = simulation(brain, garden)
  local made, fresh, from = {}, {}, {}
  local rand = love.math.random
  for _ = 1, opts.walk_crosses do
    if window then
      fresh = {}
      for _, id in ipairs(pool) do
        if made[id] then fresh[#fresh + 1] = id end
      end
    end
    local a = (#fresh > 0 and rand() < opts.fresh_bias) and fresh[rand(#fresh)] or pool[rand(#pool)]
    local b = pool[rand(#pool)]
    local r, isNew = cross(a, b)
    if isNew then
      made[r] = true
      if not window then fresh[#fresh + 1] = r end
      from[r] = { a, b }
      if found(r, from) then return end
    end
  end
end

-- The crosses needed to grow `target`, ingredients first: { { a, b, result }, ... }.
local function chainTo(target, from)
  local seen, order = {}, {}
  local function visit(w)
    local f = from[w]
    if not f or seen[w] then return end
    seen[w] = true
    visit(f[1])
    visit(f[2])
    order[#order + 1] = { f[1], f[2], w }
  end
  visit(target)
  return order
end

-- Novelty bonuses depend on what is known, and the walk knew words outside the chain, so the
-- chain must also hold when only its own crosses are made. In hard mode every step's
-- ingredients must also still be in the recent window as the chain slides it along.
function Quest.verify(brain, garden, chain)
  local _, cross = simulation(brain, garden)
  for _, step in ipairs(chain) do
    local a, b, r = step[1], step[2], step[3]
    if cross(a, b) ~= r then return false end
  end
  return true
end

-- Picks a new target for `garden` (never `avoid`), or nil when none is reachable. Returns
-- { target = id, par = crosses, chain = { { a, b, result }, ... } }.
function Quest.roll(brain, garden, avoid)
  local q = config.quest
  local knownFamily = {}
  for _, id in ipairs(garden.discovered) do knownFamily[brain.family[id]] = true end
  local groups = { {}, {}, {} }
  walk(brain, garden, q, function(w, from)
    if w == avoid then return false end
    local chain = chainTo(w, from)
    local inRange = #chain >= q.min_par and #chain <= q.max_par
    local nice = brain:rarity(w) <= q.max_tier and #brain.lower[w] >= q.min_letters
      and brain.family[w] == w and not knownFamily[w]
    local g = inRange and (nice and 1 or 2) or 3
    table.insert(groups[g], { target = w, par = #chain, chain = chain })
    return #groups[1] >= q.enough
  end)
  local tries = 0
  for _, group in ipairs(groups) do
    for i = #group, 2, -1 do
      local j = love.math.random(i)
      group[i], group[j] = group[j], group[i]
    end
    for _, c in ipairs(group) do
      if tries >= q.verify_tries then return nil end
      tries = tries + 1
      if Quest.verify(brain, garden, c.chain) then return c end
    end
  end
  return nil
end

-- Anti guidance uses normalized cosine distance, so larger scores always mean warmer.
function Quest.score(brain, id, target, anti)
  local s = brain:similarity(id, target)
  return anti and (1 - s) / 2 or s
end

-- The best guiding bloom: closest normally, furthest in Anti.
function Quest.closest(brain, discovered, target, anti)
  local best, bestS = nil, -math.huge
  for _, id in ipairs(discovered) do
    local s = Quest.score(brain, id, target, anti)
    if s > bestS then best, bestS = id, s end
  end
  return best, bestS
end

-- Anti scores already span 0..1; normal similarity uses the calibrated warmth range.
function Quest.warmth(s, anti)
  local q = config.quest
  local frac = anti and s or (s - q.warmth_floor) / (q.warmth_ceiling - q.warmth_floor)
  frac = math.max(0, math.min(1, frac))
  local level = 1
  for i, def in ipairs(q.warmth) do
    if frac >= def.min then level = i end
  end
  return frac, level
end

return Quest
