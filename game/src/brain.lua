-- The "brain": Qwen3-Embedding vectors for every element, and the combination rule.
local config = require("src.config")
local i18n = require("src.i18n")

local Brain = {}
Brain.__index = Brain

-- Explicit little-endian decoding also works in love.js, which has no native FFI.
-- Plain arrays keep the scoring loop fast even without LuaJIT compilation.
local function readArray(path, expected, format)
  local bytes = love.filesystem.read(path)
  assert(bytes and #bytes == expected * 4, i18n.t("err_data_missing"))
  local out = {}
  local offset = 1
  for i = 1, expected do
    out[i], offset = love.data.unpack(format or "<f", bytes, offset)
  end
  return out
end

-- Pruning checkpoints (dimensions scored before each Cauchy-Schwarz bound check). Vectors are
-- exported in a PCA basis, so most of each dot product lives in the first few dimensions.
local function stagesFor(dim)
  local out, last = {}, 0
  for _, f in ipairs({ 3 / 32, 1 / 4, 1 / 2 }) do
    local k = math.floor(dim * f / 8 + 0.5) * 8
    if k > last and k < dim then out[#out + 1], last = k, k end
  end
  return out
end

local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

function Brain.new()
  local self = setmetatable({}, Brain)
  local meta = require(config.data.meta)
  self.count, self.dim = meta.count, meta.dim

  self.names, self.byName = {}, {}
  for line in love.filesystem.lines(config.data.words) do
    if line ~= "" then
      local id = #self.names + 1
      self.names[id] = line
      self.byName[line:lower()] = id
    end
  end
  assert(#self.names == self.count, i18n.t("err_data_missing"))

  assert(self.dim % 8 == 0, i18n.t("err_data_missing"))
  self.vec = readArray(config.data.vectors, self.count * self.dim)
  self.hub = readArray(config.data.hub, self.count)
  self.style = readArray(config.data.style, self.count * 3)
  self.freq = readArray(config.data.freq, self.count)
  self.family = readArray(config.data.family, self.count, "<i4")
  self.lower = {}
  for id, n in ipairs(self.names) do self.lower[id] = n:lower() end
  self:buildBounds()

  self.overrides, self.overrideList = {}, {}
  self.warnings = {}
  local n = 0
  for line in love.filesystem.lines(config.data.recipes) do
    n = n + 1
    local s = trim(line)
    if s ~= "" and s:sub(1, 1) ~= "#" then
      local a, b, r = s:match("^(.-)%s*%+%s*(.-)%s*=%s*(.-)$")
      if a then
        local ia, ib, ir = self:find(a), self:find(b), self:find(r)
        for _, pair in ipairs({ { a, ia }, { b, ib }, { r, ir } }) do
          if not pair[2] then
            table.insert(self.warnings, i18n.t("err_unknown_recipe", { line = n, name = pair[1] }))
          end
        end
        if ia and ib and ir then
          self.overrides[Brain.key(ia, ib)] = ir
          table.insert(self.overrideList, { ia, ib, ir })
        end
      end
    end
  end
  return self
end

function Brain.key(a, b)
  if a > b then a, b = b, a end
  return a .. ":" .. b
end

function Brain:find(name)
  return self.byName[trim(name):lower()]
end

function Brain:name(id)
  return self.names[id]
end

-- Returns pc1, pc2, pc3 (each in -1..1) used to style the element's flower.
function Brain:styleOf(id)
  local o = (id - 1) * 3
  return self.style[o + 1], self.style[o + 2], self.style[o + 3]
end

function Brain:similarity(a, b)
  local vec, dim = self.vec, self.dim
  local oa, ob = (a - 1) * dim, (b - 1) * dim
  local s = 0
  for k = 1, dim do s = s + vec[oa + k] * vec[ob + k] end
  return s
end

-- tails[j][w] = norm of word w's coordinates after stage j; used for exact upper bounds.
function Brain:buildBounds()
  local vec, dim = self.vec, self.dim
  self.stages = stagesFor(dim)
  self.tails = {}
  for j = 1, #self.stages do self.tails[j] = {} end
  local stages, tails = self.stages, self.tails
  for w = 1, self.count do
    local o, acc, j = (w - 1) * dim, 0, #stages
    for k = dim, 1, -1 do
      if j > 0 and k == stages[j] then
        tails[j][w] = math.sqrt(acc)
        j = j - 1
      end
      local v = vec[o + k]
      acc = acc + v * v
    end
  end
  self.partial, self.bound = {}, {}
end

-- Norms of q's coordinates after each stage.
function Brain:queryTails(q)
  local out = {}
  for j, k in ipairs(self.stages) do
    local acc = 0
    for i = k + 1, self.dim do acc = acc + q[i] * q[i] end
    out[j] = math.sqrt(acc)
  end
  return out
end

-- Dot product of word w with q over dimensions from+1..to (both multiples of 8).
local function dotRange(vec, o, q, from, to)
  local s = 0
  for k = from + 1, to, 8 do
    local r = o + k
    s = s + vec[r] * q[k] + vec[r + 1] * q[k + 1] + vec[r + 2] * q[k + 2] + vec[r + 3] * q[k + 3]
          + vec[r + 4] * q[k + 4] + vec[r + 5] * q[k + 5] + vec[r + 6] * q[k + 6] + vec[r + 7] * q[k + 7]
  end
  return s
end

-- Scores every word w against query q and returns the best `n` as { id, s } by
--   dot(w, q) * inv - opts.hub * hub(w) + opts.extra(w)
-- opts: skipA/skipB (ids to exclude), skipFamily (exclude a whole inflection family),
--   unknownOnly (isKnown function: exclude known words), hub (weight), extra (costly per-word
--   adjustment, only evaluated for words that could still win) and ceiling (max of extra).
-- Words are pruned with exact Cauchy-Schwarz bounds at each stage, so the result is identical to
-- scoring everything, just ~3x cheaper.
function Brain:search(q, inv, n, opts)
  local vec, dim, count, hub, family = self.vec, self.dim, self.count, self.hub, self.family
  local stages, tails, partial, bound = self.stages, self.tails, self.partial, self.bound
  local qt = self:queryTails(q)
  local k1 = stages[1] or dim
  local t1, qt1 = tails[1], qt[1] or 0
  local skipA, skipB, skipFamily = opts.skipA or 0, opts.skipB or 0, opts.skipFamily
  local unknownOnly, hw, extra = opts.unknownOnly, opts.hub or 0, opts.extra
  local ceiling = opts.ceiling or 0

  -- Stage 1 for everyone: partial dot over the leading dims, plus a cheap seed guess.
  local seed, seedUb = nil, -math.huge
  for w = 1, count do
    if w ~= skipA and w ~= skipB and (not skipFamily or family[w] ~= skipFamily)
        and (not unknownOnly or not unknownOnly(w)) then
      local o = (w - 1) * dim
      local s = 0
      for k = 1, k1, 8 do
        local r = o + k
        s = s + vec[r] * q[k] + vec[r + 1] * q[k + 1] + vec[r + 2] * q[k + 2] + vec[r + 3] * q[k + 3]
              + vec[r + 4] * q[k + 4] + vec[r + 5] * q[k + 5] + vec[r + 6] * q[k + 6] + vec[r + 7] * q[k + 7]
      end
      partial[w] = s
      local ub = (s + (t1 and t1[w] * qt1 or 0)) * inv - hw * hub[w]
      bound[w] = ub
      if ub > seedUb then seed, seedUb = w, ub end
    else
      bound[w] = -math.huge
    end
  end
  if not seed then return {} end

  local top, nst = {}, #stages
  local floor = -math.huge -- score needed to enter the top n (minus the extra ceiling)
  local function consider(w)
    local o = (w - 1) * dim
    local s, from = partial[w], k1
    local b = -hw * hub[w]
    for j = 2, nst do
      local to = stages[j]
      s = s + dotRange(vec, o, q, from, to)
      from = to
      if (s + tails[j][w] * qt[j]) * inv + b < floor then return end
    end
    if from < dim then s = s + dotRange(vec, o, q, from, dim) end
    local score = s * inv + b
    if score < floor then return end
    if extra then score = score + extra(w) end
    if #top < n or score > top[n].s or (score == top[n].s and w < top[n].id) then
      local i = math.min(#top + 1, n)
      top[i] = { id = w, s = score }
      while i > 1 and (top[i].s > top[i - 1].s or (top[i].s == top[i - 1].s and top[i].id < top[i - 1].id)) do
        top[i], top[i - 1] = top[i - 1], top[i]
        i = i - 1
      end
      if #top == n then floor = top[n].s - ceiling end
    end
  end

  consider(seed)
  for w = 1, count do
    -- Excluded words have bound -inf, which would still pass `>= floor` while floor is -inf.
    local ub = bound[w]
    if ub > -math.huge and ub >= floor and w ~= seed then consider(w) end
  end
  return top
end

-- True when x is a trivial variant of y: same inflection family (Waves/Wave), a tiny suffix
-- (Plant/Planta) or a sibling derivation (Connecting/Connection). Compounds like
-- Water/Waterfall are not variants.
function Brain:isVariant(x, y)
  if x == y or self.family[x] == self.family[y] then return true end
  local sx, sy = self.lower[x], self.lower[y]
  local lx, ly = #sx, #sy
  local n, m = 0, math.min(lx, ly)
  while n < m and sx:byte(n + 1) == sy:byte(n + 1) do n = n + 1 end
  if n < 4 then return false end
  local lo, hi = math.min(lx, ly) - n, math.max(lx, ly) - n
  return (lo == 0 and hi <= 1) or (lo > 0 and n >= 5 and hi <= 4)
end

-- Rarity tier (1 = common .. #config.rarity) from the word's Zipf frequency.
function Brain:rarity(id)
  local f = self.freq[id]
  for tier, def in ipairs(config.rarity) do
    if f >= def.min_zipf then return tier end
  end
  return #config.rarity
end

-- Last-pair rescue restricts scoring to unknown words, even over a known override.
-- Score: cos(w, a + b) - hub_penalty * hub(w) - variant_penalty * [w is a variant of a or b]
--        + novelty_bonus * [neither w nor its inflection root is known]
function Brain:combine(a, b, isKnown, requireNew, anti)
  local override = not anti and self.overrides[Brain.key(a, b)]
  if override and (not requireNew or not isKnown(override)) then return override, true end

  local dim, vec, family = self.dim, self.vec, self.family
  local oa, ob = (a - 1) * dim, (b - 1) * dim
  local mix, norm = {}, 0
  for k = 1, dim do
    local v = vec[oa + k] + vec[ob + k]
    mix[k] = anti and -v or v
    norm = norm + v * v
  end
  norm = math.sqrt(norm)
  if norm < 1e-6 then norm = 1 end

  -- Negate the query, not the search scale: pruning needs a positive scale.
  -- With unit vectors, maximizing this dot product finds the furthest word from the blend.
  if anti then
    local top = self:search(mix, 1 / norm, 1, {
      skipA = a, skipB = b, unknownOnly = requireNew and isKnown or nil,
    })
    assert(top[1], i18n.t("err_no_candidate"))
    return top[1].id, false
  end

  local novelty, variant = config.novelty_bonus, config.variant_penalty
  local function extra(w)
    local e = 0
    if isKnown and not isKnown(w) and not isKnown(family[w]) then e = novelty end
    if self:isVariant(w, a) or self:isVariant(w, b) then e = e - variant end
    return e
  end
  local top = self:search(mix, 1 / norm, 1, {
    skipA = a, skipB = b, unknownOnly = requireNew and isKnown or nil,
    hub = config.hub_penalty, extra = extra, ceiling = isKnown and novelty or 0,
  })
  assert(top[1], i18n.t("err_no_candidate"))
  return top[1].id, false
end

-- The n closest other elements (for tooltips), skipping trivial variants of the element itself.
function Brain:neighbors(id, n)
  local dim, vec = self.dim, self.vec
  local q, o = {}, (id - 1) * dim
  for k = 1, dim do q[k] = vec[o + k] end
  -- Variants sink below every genuine neighbour (similarities are within -1..1).
  local function extra(w) return self:isVariant(w, id) and -10 or 0 end
  local out = {}
  for _, hit in ipairs(self:search(q, 1, n, { skipA = id, skipFamily = self.family[id], extra = extra })) do
    if hit.s > -5 then out[#out + 1] = hit end
  end
  return out
end

return Brain
