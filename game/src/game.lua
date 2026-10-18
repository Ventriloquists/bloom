-- Bloomcraft: the garden (canvas), the seed vault (sidebar) and everything in between.
local utf8 = require("utf8")
local config = require("src.config")
local i18n = require("src.i18n")
local theme = require("src.theme")
local Flower = require("src.flower")
local Petals = require("src.petals")
local Sound = require("src.sound")
local Save = require("src.save")
local Quest = require("src.quest")
local Idle = require("src.idle")
local Recent = require("src.recent")
local Settings = require("src.settings")
local Dialog = require("src.dialog")

local t = i18n.t
local lg = love.graphics

local Game = {}

local CHIP_H, ICON_R, PAD, ICON_GAP = 40, 13, 10, 8
local GRID_GAP_X, GRID_GAP_Y = 10, 12
local MERGE_TIME, POP_TIME = 0.16, 0.38
local BANNER_TIME = 2.6
local RING_TIME, FLOAT_TIME = 0.65, 1.1

local G -- current game state
local buttons

-- Helpers ---------------------------------------------------------------------------------

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function lerp(a, b, k) return a + (b - a) * k end
local function easeOutBack(x)
  local c1, c3 = 1.70158, 2.70158
  return 1 + c3 * (x - 1) ^ 3 + c1 * (x - 1) ^ 2
end
local function easeOutCubic(x) return 1 - (1 - x) ^ 3 end

local function within(px, py, x, y, w, h)
  return px >= x and px <= x + w and py >= y and py <= y + h
end

local GEM_W = 16

local function tierOf(id) return G.brain:rarity(id) end
local function tierColor(tier) return theme[config.rarity[tier].color] or theme.cream end

local function chipWidth(id)
  local w = G.widthCache[id]
  if not w then
    w = PAD + ICON_R * 2 + ICON_GAP + theme.fonts.chip:getWidth(G.brain:name(id)) + PAD + 4
    if tierOf(id) > 1 then w = w + GEM_W end
    G.widthCache[id] = w
  end
  return w
end

-- Names that do not fit their chip are shortened once per (id, width).
local function fittedName(id, maxText)
  local key = id * 4096 + math.floor(maxText)
  local name = G.truncCache[key]
  if name then return name end
  name = G.brain:name(id)
  local font = theme.fonts.chip
  if font:getWidth(name) > maxText then
    while #name > 1 and font:getWidth(name .. t("ellipsis")) > maxText do
      name = name:sub(1, (utf8.offset(name, -1) or #name) - 1)
    end
    name = name .. t("ellipsis")
  end
  G.truncCache[key] = name
  return name
end

-- A small faceted gem marks uncommon and rarer blooms.
local function drawGem(tier, x, y, spin)
  local r = 4 + tier
  lg.push()
  lg.translate(x, y)
  lg.rotate(spin)
  theme.color(tierColor(tier))
  lg.polygon("fill", 0, -r, r * 0.8, 0, 0, r, -r * 0.8, 0)
  theme.color(theme.ink)
  lg.setLineWidth(1.8)
  lg.polygon("line", 0, -r, r * 0.8, 0, 0, r, -r * 0.8, 0)
  lg.pop()
end

-- All layout is in UI units: window points divided by theme.scale.
local function layoutMetrics()
  local W, H = theme.size()
  local sw = clamp(math.floor(W * 0.3), 330, 460)
  return W, H, W - sw, sw
end

local function mousePos()
  local x, y = love.mouse.getPosition()
  return x / theme.scale, y / theme.scale
end

local function markDirty() G.saveTimer = 0.4 end
local function animationTime() return G.settings.reducedMotion and 0 or G.time end

local function saveFailed(err)
  G.saveError = t("save_failed")
  print(t("save_error_detail", { detail = tostring(err) }))
end

-- Flower icons are rendered once (antialiased, via a small MSAA stamp) and packed into shared
-- atlas pages, so thousands of discoveries cost a few textures instead of one canvas each.
local ICON_SIZE = ICON_R * 2 + 6
local ATLAS_COLS = 32

local function icon(id)
  local entry = G.iconCache[id]
  if entry then return entry[1], entry[2] end
  local atlas = G.atlas
  local dpi = lg.getDPIScale() * theme.scale
  if not atlas then
    atlas = { pages = {}, used = ATLAS_COLS * ATLAS_COLS,
      stamp = lg.newCanvas(ICON_SIZE, ICON_SIZE, { dpiscale = dpi, msaa = 4 }) }
    G.atlas = atlas
  end
  if atlas.used >= ATLAS_COLS * ATLAS_COLS then
    local side = ICON_SIZE * ATLAS_COLS
    local page = lg.newCanvas(side, side, { dpiscale = dpi })
    lg.push("all")
    lg.setCanvas(page)
    lg.clear(0, 0, 0, 0)
    lg.pop()
    atlas.pages[#atlas.pages + 1] = page
    atlas.used = 0
  end
  local page = atlas.pages[#atlas.pages]
  local col, row = atlas.used % ATLAS_COLS, math.floor(atlas.used / ATLAS_COLS)
  atlas.used = atlas.used + 1
  -- The scissor must be cleared before switching canvas, or it clips the offscreen render.
  local sx, sy, sw, sh = lg.getScissor()
  lg.setScissor()
  lg.push("all")
  lg.origin()
  lg.setCanvas(atlas.stamp)
  lg.clear(0, 0, 0, 0)
  Flower.draw(Flower.styleFor(G.brain, id), ICON_SIZE / 2, ICON_SIZE / 2, ICON_R, 0, 1.6)
  lg.setCanvas(page)
  lg.setBlendMode("replace", "premultiplied")
  lg.setColor(1, 1, 1, 1)
  lg.draw(atlas.stamp, col * ICON_SIZE, row * ICON_SIZE)
  lg.pop()
  if sx then lg.setScissor(sx, sy, sw, sh) end
  local quad = lg.newQuad(col * ICON_SIZE, row * ICON_SIZE, ICON_SIZE, ICON_SIZE, page:getDimensions())
  G.iconCache[id] = { page, quad }
  return page, quad
end

local function drawIcon(id, x, y)
  local page, quad = icon(id)
  lg.setBlendMode("alpha", "premultiplied")
  lg.setColor(1, 1, 1, 1)
  lg.draw(page, quad, x, y)
  lg.setBlendMode("alpha", "alphamultiply")
end

-- State -----------------------------------------------------------------------------------

local function freshGarden(hard)
  local garden = { discovered = {}, known = {}, recipes = {}, firstFrom = {}, muted = Sound.muted, sort = "time",
    questsDone = 0, hard = hard or nil, recent = hard and {} or nil,
    nectar = 0, speed = 0, spread = 0, yield = 0, chain = 0, shuffle = 0 }
  for id = 1, config.start_count do
    garden.discovered[#garden.discovered + 1] = id
    garden.known[id] = true
    if hard then garden.recent[#garden.recent + 1] = id end
  end
  return garden
end

-- Hard mode: rank of each bloom in the recent window (1 = oldest), nil once it has wilted.
local function syncRecent()
  G.recentRank = {}
  if not G.garden.hard then return end
  for i, id in ipairs(G.garden.recent) do G.recentRank[id] = i end
end

-- Whether a bloom can be crossed right now (always, outside hard mode).
local function usable(id)
  return not G.garden.hard or G.recentRank[id] ~= nil
end

-- The oldest bloom of a full window: the next one to wilt.
local function wiltsNext(id)
  return G.garden.hard and G.recentRank[id] == 1 and #G.garden.recent >= config.hard.window
end

-- Blooms that can be crossed right now.
local function usableList()
  return G.garden.hard and G.garden.recent or G.garden.discovered
end

local function refreshProgress()
  if G.garden.hard then
    G.untried = Recent.untried(G.garden.recent, G.garden.recipes, G.brain.key)
    return
  end
  local n = #G.garden.discovered
  G.untried = n * (n + 1) / 2
  for key in pairs(G.garden.recipes) do
    local a, b = key:match("^(%d+):(%d+)$")
    if a and G.garden.known[tonumber(a)] and G.garden.known[tonumber(b)] then
      G.untried = G.untried - 1
    end
  end
end

-- Milestones bracketing `n` discoveries: the last one reached and the next one to aim for.
local function milestoneRange(n)
  local prev, total = 0, G.brain.count
  for _, m in ipairs(config.milestones) do
    if m >= total then break end
    if m > n then return prev, m end
    prev = m
  end
  return prev, total
end

local function isMilestone(n)
  if n == G.brain.count then return true end
  for _, m in ipairs(config.milestones) do
    if m == n then return true end
  end
  return false
end

local function discover(id, a, b)
  if G.garden.known[id] then return false end
  G.garden.known[id] = true
  table.insert(G.garden.discovered, id)
  G.untried = G.untried + #G.garden.discovered
  for _, other in ipairs(G.garden.discovered) do
    if G.garden.recipes[G.brain.key(id, other)] then G.untried = G.untried - 1 end
  end
  G.garden.firstFrom[id] = { a, b }
  G.newSet[id] = true
  G.layoutDirty = true
  if isMilestone(#G.garden.discovered) then
    G.pendingMilestone = #G.garden.discovered
  end
  return true
end

local function newItem(id, x, y, popIn)
  local item = { id = id, x = x, y = y, w = chipWidth(id), h = CHIP_H, born = popIn and G.time or -10, rot = 0,
    ripe = 0, drifts = 0 }
  table.insert(G.items, item)
  return item
end

local function removeItem(item)
  for i, it in ipairs(G.items) do
    if it == item then
      table.remove(G.items, i)
      return
    end
  end
end

local function clampItem(item)
  local _, H, cw = layoutMetrics()
  item.x = clamp(item.x, item.w / 2 + 8, cw - item.w / 2 - 12)
  item.y = clamp(item.y, item.h / 2 + 8, buttons()[1].y - item.h / 2 - 12)
end

-- The quest card sits top-right in the garden; on narrow gardens it overlaps the title rather
-- than pushing further into the canvas. Minimized, it shrinks to a single row.
local QUEST_W, QUEST_H, QUEST_H_EMPTY, QUEST_H_MIN, QUEST_TOGGLE = 330, 168, 72, 60, 26

local function questGeometry()
  local _, _, cw = layoutMetrics()
  local q = G.garden.quest
  local min = G.settings.questMin
  local x, y = math.max(34, cw - QUEST_W - 30), 26
  local h = min and QUEST_H_MIN or (q and QUEST_H or QUEST_H_EMPTY)
  local geo = { x = x, y = y, w = QUEST_W, h = h, min = min }
  -- Minimized, the toggle is centred on the row below the sticker.
  local ty = min and y + h / 2 + 4 - QUEST_TOGGLE / 2 or y + 10
  geo.toggle = { x = x + QUEST_W - QUEST_TOGGLE - 12, y = ty, w = QUEST_TOGGLE, h = QUEST_TOGGLE }
  if q and not min then
    local label = q.done and t("quest_next") or t("quest_skip")
    local bw = theme.fonts.sticker:getWidth(label) + 22
    geo.button = { x = x + QUEST_W - bw - 14, y = y + h - 38, w = bw, h = 26, label = label, done = q.done }
    -- Pollen drift's nectar buys a hint for an open quest.
    if not q.done and not q.hint and Idle.unlocked(G.garden) then
      local cost = config.idle.hint_cost
      local hl = t("quest_hint_btn", { cost = cost })
      local hw = theme.fonts.sticker:getWidth(hl) + 22
      geo.hint = { x = geo.button.x - hw - 8, y = geo.button.y, w = hw, h = 26, label = hl,
        afford = G.garden.nectar >= cost }
    end
  end
  return geo
end

-- The card's rectangle while it is shown, so planting and tidying can keep clear of it.
local function questRect()
  if not G.garden.quest and not G.questBlocked then return nil end
  return questGeometry()
end

-- Until pollen drift unlocks (normal mode), a note under the title says how far away it is.
local IDLE_Y, IDLE_ROW = 128, 32

local function idleGeometry()
  if G.garden.hard or Idle.unlocked(G.garden) then return nil end
  local text = t("idle_locked", { n = config.idle.unlock, found = #G.garden.discovered })
  return { x = 34, y = IDLE_Y, w = theme.fonts.small:getWidth(text) + 52, h = IDLE_ROW, text = text, locked = true }
end

-- What an upgrade does at `level`, e.g. "19 s ripening" or "ON".
local function upgradeValue(key, level)
  if key == "speed" then return t("shop_value_speed", { v = string.format("%.0f", Idle.ripenTime(level)) }) end
  if key == "spread" then return t("shop_value_spread", { v = Idle.neighbours(level) }) end
  if key == "yield" then return t("shop_value_yield", { v = level }) end
  return t(level > 0 and "shop_on" or "shop_off")
end

-- Nectar earned by pollen drift over the last minute.
local function nectarPerMinute()
  local n = 0
  for i = #G.nectarLog, 1, -1 do
    if G.time - G.nectarLog[i][1] > 60 then table.remove(G.nectarLog, i) else n = n + G.nectarLog[i][2] end
  end
  return n
end

-- The upgrade shop slides in over the vault once pollen drift is unlocked (normal mode). Its
-- tab on the vault's edge always shows, with the nectar count, and opens or closes it. The
-- shop holds the nectar counter, then one "seed packet" row per upgrade: a coloured card with
-- an icon badge, name, level pips, effect, and a price sticker (the button) on the right.
local TAB_W, TAB_H, TAB_Y = 58, 66, 214
local SHOP_COUNTER_Y, SHOP_COUNTER_H, SHOP_ROW_H, SHOP_GAP = 60, 50, 52, 9

-- Each upgrade's packet colour (a theme colour name).
local UPGRADE_COLOR = { speed = "orange", spread = "sky", yield = "yellow", chain = "violet", shuffle = "green" }

local function shopGeometry()
  if not Idle.unlocked(G.garden) then return nil end
  local W, H, cw, sw = layoutMetrics()
  local k = G.shopK or 0
  local x = cw + (1 - k) * (sw + 10)
  local geo = { x = x, y = 0, w = sw, h = H, k = k, open = G.settings.shopOpen,
    tab = { x = cw - TAB_W, y = TAB_Y, w = TAB_W + 4, h = TAB_H },
    counter = { x = x + 22, y = SHOP_COUNTER_Y, w = sw - 44, h = SHOP_COUNTER_H }, rows = {} }
  local y = SHOP_COUNTER_Y + SHOP_COUNTER_H + 14
  local afford = false
  for _, key in ipairs(Idle.upgrades) do
    local level = G.garden[key]
    local cost = Idle.cost(key, level)
    local label = cost and t("shop_buy", { cost = cost }) or t("shop_max")
    local bw = theme.fonts.sticker:getWidth(label) + 18
    local row = { key = key, x = x + 22, y = y, w = sw - 44, h = SHOP_ROW_H, level = level, max = Idle.maxLevel(key),
      color = theme[UPGRADE_COLOR[key]] }
    row.button = { key = key, x = row.x + row.w - bw - 12, y = y + (SHOP_ROW_H - 24) / 2, w = bw, h = 24, label = label,
      cost = cost, afford = cost ~= nil and G.garden.nectar >= cost }
    afford = afford or row.button.afford
    geo.rows[#geo.rows + 1] = row
    y = y + SHOP_ROW_H + SHOP_GAP
  end
  geo.afford = afford
  geo.bottom = y - SHOP_GAP
  return geo
end

local function freeSpot(id)
  local _, H, cw = layoutMetrics()
  local w = chipWidth(id)
  local card = questRect()
  local panel = idleGeometry()
  local top = panel and panel.y + panel.h + CHIP_H / 2 + 18 or 170
  local best, bestD = nil, -1
  for _ = 1, 24 do
    local x = lerp(60 + w / 2, cw - 60 - w / 2, love.math.random())
    local y = lerp(top, buttons()[1].y - CHIP_H / 2 - 12, love.math.random())
    local d = math.huge
    for _, it in ipairs(G.items) do
      d = math.min(d, math.abs(it.x - x) / (it.w + w) * 2 + math.abs(it.y - y) / CHIP_H)
    end
    if card and within(x, y, card.x - w / 2 - 12, card.y - CHIP_H / 2 - 12, card.w + w + 24, card.h + CHIP_H + 24) then
      d = -0.5 -- only if every candidate spot is under the card
    end
    if d > bestD then best, bestD = { x, y }, d end
  end
  return best[1], best[2]
end

-- The nearest spot around (x, y) where a bloom grown by pollen drift overlaps no other chip,
-- so a cluster keeps growing within pollen reach; failing that, the least crowded one.
local function nearSpot(id, x, y)
  local w = chipWidth(id)
  local card = questRect()
  local best, fewest = { x = x, y = y }, math.huge
  for ring = 1, 3 do
    for k = 0, 11 do
      local a = (k + ring * 0.5) / 12 * math.pi * 2
      local c = { x = x + math.cos(a) * (w / 2 + 44) * ring, y = y + math.sin(a) * (CHIP_H + 16) * ring,
        w = w, h = CHIP_H }
      clampItem(c)
      local overlaps = 0
      for _, it in ipairs(G.items) do
        if math.abs(it.x - c.x) < (it.w + w) / 2 + 8 and math.abs(it.y - c.y) < CHIP_H + 8 then
          overlaps = overlaps + 1
        end
      end
      if card and within(c.x, c.y, card.x - w / 2 - 12, card.y - CHIP_H / 2 - 12, card.w + w + 24, card.h + CHIP_H + 24) then
        overlaps = overlaps + 100
      end
      if overlaps == 0 then return c.x, c.y end
      if overlaps < fewest then best, fewest = c, overlaps end
    end
  end
  return best.x, best.y
end

-- Sidebar layout --------------------------------------------------------------------------

-- Search matches whose name starts with the query come first, then other substring matches;
-- each group keeps the chosen sort order. In hard mode wilted blooms sink below usable ones.
local function filteredList()
  local query = G.search:lower()
  local lower = G.brain.lower
  local list = {}
  for _, id in ipairs(G.garden.discovered) do
    if query == "" or lower[id]:find(query, 1, true) then
      list[#list + 1] = id
    end
  end
  if G.garden.sort == "name" then
    table.sort(list, function(a, b) return lower[a] < lower[b] end)
  else
    local rev = {}
    for i = #list, 1, -1 do rev[#rev + 1] = list[i] end
    list = rev
  end
  if query ~= "" then
    local first, rest = {}, {}
    for _, id in ipairs(list) do
      local bucket = (lower[id]:sub(1, #query) == query) and first or rest
      bucket[#bucket + 1] = id
    end
    for _, id in ipairs(rest) do first[#first + 1] = id end
    list = first
  end
  if G.garden.hard then
    local live, wilted = {}, {}
    for _, id in ipairs(list) do
      local bucket = usable(id) and live or wilted
      bucket[#bucket + 1] = id
    end
    -- Newest-first follows the window itself, so revived blooms lead and the next to wilt trails.
    if G.garden.sort == "time" and query == "" then
      table.sort(live, function(a, b) return G.recentRank[a] > G.recentRank[b] end)
    end
    for _, id in ipairs(wilted) do live[#live + 1] = id end
    list = live
  end
  return list
end

local function sidebarGeometry()
  local W, H, px, sw = layoutMetrics()
  local text = Game.progressText()
  local c = G.sgCache
  if c and c.W == W and c.H == H and c.text == text then return c.geo end
  local inner = px + 22
  local _, lines = theme.fonts.body:getWrap(text, sw - 72)
  local progressH = #lines * theme.fonts.body:getHeight() + 20
  local geo = {
    x = px, w = sw, innerX = inner, innerW = sw - 44,
    search = { x = inner, y = 92, w = sw - 44, h = 46 },
    sortY = 152,
    gridY = 202, gridH = H - 202 - progressH - 28,
    progress = { x = inner, y = H - progressH - 14, w = sw - 44, h = progressH },
    W = W, H = H,
  }
  G.sgCache = { W = W, H = H, text = text, geo = geo }
  return geo
end

local function relayout()
  local sg = sidebarGeometry()
  local list = filteredList()
  local cells, x, y = {}, 0, 0
  local maxW = sg.innerW - 10
  for _, id in ipairs(list) do
    local w = math.min(chipWidth(id), maxW)
    if x > 0 and x + w > maxW then
      x, y = 0, y + CHIP_H + GRID_GAP_Y
    end
    cells[#cells + 1] = { id = id, x = x, y = y, w = w }
    x = x + w + GRID_GAP_X
  end
  G.cells = cells
  G.contentH = (#cells > 0) and (y + CHIP_H + 8) or 0
  G.layoutDirty = false
  G.layoutW, G.layoutH = sg.W, sg.H
end

local function maxScroll()
  local sg = sidebarGeometry()
  return math.max(0, G.contentH - sg.gridH)
end

-- Buttons ---------------------------------------------------------------------------------

buttons = function()
  local _, H, cw = layoutMetrics()
  local defs = {
    { key = "clear", label = t("btn_clear"), fill = theme.cream },
    { key = "tidy", label = t("btn_tidy"), fill = theme.green },
    { key = "mute", label = Sound.muted and t("btn_unmute") or t("btn_mute"), fill = theme.sky },
    { key = "reset", label = t("btn_reset"), fill = theme.pink },
    { key = "mode", label = G.garden.hard and t("btn_mode_hard") or t("btn_mode_normal"),
      fill = G.garden.hard and theme.violet or theme.white },
    { key = "help", label = t("btn_help"), fill = theme.yellow },
  }
  local x, row = 28, 0
  for _, b in ipairs(defs) do
    b.w = theme.fonts.button:getWidth(b.label) + 32
    b.text = theme.onColor(b.fill)
    b.h = 42
    if x + b.w > cw - 20 then x, row = 28, row + 1 end
    b.x, b.row = x, row
    x = x + b.w + 14
  end
  for _, b in ipairs(defs) do b.y = H - 66 - (row - b.row) * 54 end
  return defs
end


-- Actions ---------------------------------------------------------------------------------

local function poof(item)
  Petals.burst(item.x, item.y, 8, { theme.ink, theme.white }, 140)
  Sound.play("poof")
end

local function tidy()
  local _, _, cw = layoutMetrics()
  local card = questRect()
  local panel = idleGeometry()
  local top = panel and panel.y + panel.h + 12 or 160
  local x, y = 40, card and math.max(top, card.y + card.h + 18) or top
  for _, it in ipairs(G.items) do
    if x + it.w > cw - 30 then x, y = 40, y + CHIP_H + 20 end
    it.tx, it.ty = x + it.w / 2, y + CHIP_H / 2
    local target = { x = it.tx, y = it.ty, w = it.w, h = it.h }
    clampItem(target)
    it.tx, it.ty = target.x, target.y
    x = x + it.w + 18
  end
  markDirty()
end

local function startMerge(a, b)
  a.merging, b.merging = true, true
  table.insert(G.merges, {
    a = a, b = b, t = 0,
    mx = (a.x + b.x) / 2, my = (a.y + b.y) / 2,
    ax = a.x, ay = a.y, bx = b.x, by = b.y,
  })
end

local function addRing(x, y, color, radius, delay)
  table.insert(G.rings, { x = x, y = y, color = color, r = radius, t = -(delay or 0) })
end

local function addFloater(x, y, text)
  table.insert(G.floaters, { x = x, y = y, text = text, t = 0 })
end

-- Hard mode refuses wilted blooms with a toast and a puff.
local function refuseWilted()
  G.toast = { text = t("toast_wilted", { n = config.hard.window }), t = 0 }
  Sound.play("poof", 0.7)
end

-- Quest ------------------------------------------------------------------------------------

local function questActive()
  local q = G.garden.quest
  return q ~= nil and not q.done
end

local function refreshQuestBest()
  local q = G.garden.quest
  G.questBest = nil
  if q then
    local id, s = Quest.closest(G.brain, usableList(), q.target)
    if id then G.questBest = { id = id, s = s } end
  end
end

-- Starts a new quest. If none is reachable, an unfinished quest is kept (returns false).
local function rollQuest()
  local rolled = Quest.roll(G.brain, G.garden, G.garden.quest and G.garden.quest.target)
  if rolled then
    G.garden.quest = { target = rolled.target, par = rolled.par, crosses = 0, done = false }
    G.questChain, G.questBlocked = rolled.chain, nil
    G.garden.questChain = rolled.chain
    markDirty()
  elseif not questActive() then
    G.garden.quest, G.questChain, G.garden.questChain = nil, nil, nil
    -- Retried once a new recipe has been tried (or, in hard mode, the window has slid).
    G.questBlocked = G.recipeVersion + G.windowVersion
  end
  refreshQuestBest()
  return rolled ~= nil
end

-- A new bloom either completes the quest or may bring the garden closer to its target.
local function questDiscovered(id, item)
  local q = G.garden.quest
  local s = G.brain:similarity(id, q.target)
  if q.hint and q.hint[3] == id then q.hint = nil end
  if id == q.target then
    q.done = true
    G.garden.questsDone = G.garden.questsDone + 1
    G.questBest = { id = id, s = s }
    table.insert(G.banners, { quest = id, n = G.garden.questsDone, crosses = q.crosses, par = q.par, t = 0 })
  elseif not G.questBest or s > G.questBest.s then
    G.questBest = { id = id, s = s }
    addFloater(item.x, item.y + CHIP_H, t("float_warmer"))
  end
end

local function pressQuestButton()
  local wasDone = G.garden.quest and G.garden.quest.done
  if rollQuest() then
    Sound.play(wasDone and "bloom" or "pick", wasDone and 1.1 or 0.9)
  else
    G.toast = { text = t("toast_no_quest"), t = 0 }
    Sound.play("poof", 0.8)
  end
end

local function toggleShop()
  G.settings.shopOpen = not G.settings.shopOpen
  G.hoverKey = nil
  Sound.play("pick", G.settings.shopOpen and 1.1 or 0.9)
  markDirty()
end

local function toggleQuestCard()
  G.settings.questMin = not G.settings.questMin
  Sound.play("pick", G.settings.questMin and 0.9 or 1.1)
  markDirty()
end

-- Crosses two blooms: a known recipe replays, an untried pair spends one combination. Only the
-- player's own crosses (`drifted` false) count toward quest par. Returns the result and whether
-- it is a new discovery.
local function cross(ia, ib, drifted)
  local key = G.brain.key(ia, ib)
  local result = G.garden.recipes[key]
  if not result then
    local requireNew = G.untried == 1 and #G.garden.discovered < G.brain.count
    result = G.brain:combine(ia, ib, function(w) return G.garden.known[w] end, requireNew)
    G.garden.recipes[key] = result
    G.untried = G.untried - 1
    G.recipeVersion = G.recipeVersion + 1
    G.layoutDirty = true
    if questActive() and not drifted then G.garden.quest.crosses = G.garden.quest.crosses + 1 end
  end
  local isNew = discover(result, ia, ib)
  if G.garden.hard then
    Recent.touch(G.garden.recent, result, config.hard.window)
    G.windowVersion = G.windowVersion + 1
    syncRecent()
    refreshProgress()
    G.layoutDirty = true
  end
  return result, isNew
end

-- Fanfare for a new discovery at (x, y): petals, rings, banner, quest progress, milestones.
local function celebrate(result, ia, ib, x, y, drifted)
  local style = Flower.styleFor(G.brain, result)
  local tier = tierOf(result)
  local def, color = config.rarity[tier], tierColor(tier)
  Petals.burst(x, y, def.petals,
    { style.petal, style.inner, style.center, theme.yellow, theme.pink, color }, 420 + 50 * (tier - 1))
  Sound.play("bloom", def.pitch)
  addRing(x, y, color, 70 + 25 * tier)
  if tier >= 3 then
    addRing(x, y, style.petal, 120 + 40 * tier, 0.12)
    G.shake = math.max(G.shake, 3 + 3 * (tier - 3))
  end
  table.insert(G.banners, { id = result, a = ia, b = ib, t = 0, tier = tier, drifted = drifted })
  if questActive() then questDiscovered(result, { x = x, y = y }) end
  if G.pendingMilestone then
    table.insert(G.banners, { milestone = G.pendingMilestone, t = 0 })
    G.pendingMilestone = nil
  end
end

local function finishMerge(m)
  removeItem(m.a)
  removeItem(m.b)
  local ia, ib = m.a.id, m.b.id
  local result, isNew = cross(ia, ib, false)
  local item = newItem(result, m.mx, m.my, true)
  clampItem(item)
  local style = Flower.styleFor(G.brain, result)
  if isNew then
    celebrate(result, ia, ib, item.x, item.y, false)
  else
    Petals.burst(item.x, item.y, 16, { style.petal, style.inner }, 240)
    Sound.play("pop")
    G.flash[result] = G.time
    addFloater(item.x, item.y - CHIP_H, t("float_known"))
  end
  -- The window slid, so the closest usable bloom may have wilted.
  if G.garden.hard and questActive() then refreshQuestBest() end
  markDirty()
end

-- Pollen drift ----------------------------------------------------------------------------

local function inGarden(item)
  for _, it in ipairs(G.items) do
    if it == item then return true end
  end
  return false
end

-- A chip can ripen and drift unless it is being dragged, merged or still has pollen in flight.
local function driftFree(item)
  return not item.merging and item.drifts == 0 and item ~= (G.drag and G.drag.item)
end

local function finishDrift(d)
  d.a.drifts, d.b.drifts = d.a.drifts - 1, d.b.drifts - 1
  G.driftKeys[d.key] = nil
  -- A parent merged away or cleared mid-flight takes its pollen with it.
  if not inGarden(d.a) or not inGarden(d.b) then return end
  d.a.ripe, d.b.ripe = 0, 0
  local ia, ib = d.a.id, d.b.id
  local result, isNew = cross(ia, ib, true)
  local mx, my = (d.a.x + d.b.x) / 2, (d.a.y + d.b.y) / 2
  local nectar = (isNew and config.rarity[tierOf(result)].nectar or config.idle.nectar_known) + G.garden.yield
  G.garden.nectar = G.garden.nectar + nectar
  table.insert(G.nectarLog, { G.time, nectar })
  addFloater(mx, my - CHIP_H, t("float_nectar", { n = nectar }))
  if isNew then
    local x, y = mx, my
    if #G.items < config.idle.max_items then
      x, y = nearSpot(result, mx, my)
      -- Chain: drift-grown blooms are born ripe and can drift on straight away.
      newItem(result, x, y, true).ripe = G.garden.chain > 0 and 1 or 0
    end
    celebrate(result, ia, ib, x, y, true)
  else
    local style = Flower.styleFor(G.brain, result)
    Petals.burst(mx, my, 10, { style.petal, theme.yellow }, 180)
    Sound.play("pop", 1.2)
    G.flash[result] = G.time
  end
  markDirty()
end

-- Ripens chips, pairs ripe neighbours whose cross is untried, and lands drifts in flight.
local function updateDrift(dt)
  if not Idle.unlocked(G.garden) then return end
  if not G.garden.idleAnnounced then
    G.garden.idleAnnounced = true
    table.insert(G.banners, { idle = true, t = 0 })
    markDirty()
  end
  if G.dialog then return end
  local rate = dt / Idle.ripenTime(G.garden.speed)
  for _, it in ipairs(G.items) do
    if driftFree(it) and it.ripe < 1 then it.ripe = math.min(1, it.ripe + rate) end
  end
  -- A ripe bloom sends pollen to as many ripe neighbours as its spread level allows, at once.
  local limit = Idle.neighbours(G.garden.spread)
  for _, a in ipairs(G.items) do
    if a.ripe >= 1 and driftFree(a) then
      for _, b in ipairs(Idle.partners(a, G.items, G.garden.recipes, G.brain.key, G.driftKeys, driftFree, limit)) do
        local key = G.brain.key(a.id, b.id)
        a.drifts, b.drifts, G.driftKeys[key] = a.drifts + 1, b.drifts + 1, true
        table.insert(G.drifts, { a = a, b = b, key = key, t = 0, seed = love.math.random() * 10 })
      end
    end
  end
  for i = #G.drifts, 1, -1 do
    local d = G.drifts[i]
    d.t = G.settings.reducedMotion and config.idle.drift_time or d.t + dt
    if d.t >= config.idle.drift_time then
      table.remove(G.drifts, i)
      finishDrift(d)
    end
  end
  -- Shuffle: a garden stalled for a few seconds has its chips swap places.
  if G.garden.shuffle > 0 and #G.drifts == 0 and Idle.stalled(G.items, G.garden.recipes, G.brain.key, driftFree) then
    G.stallTime = (G.stallTime or 0) + dt
    if G.stallTime >= config.idle.shuffle_delay then
      G.stallTime = 0
      for i, spot in ipairs(Idle.shuffle(G.items, love.math.random)) do
        local it = G.items[i]
        local target = { x = spot[1], y = spot[2], w = it.w, h = it.h }
        clampItem(target)
        it.tx, it.ty = target.x, target.y
      end
      addFloater(G.items[1].tx, G.items[1].ty - CHIP_H, t("float_shuffle"))
      Sound.play("drop", 1.2)
      markDirty()
    end
  else
    G.stallTime = 0
  end
end

-- Buys the next level of an upgrade (`Idle.upgrades`: "speed" or "spread") with nectar.
local function buyUpgrade(key)
  local cost = Idle.cost(key, G.garden[key])
  if not cost then return false end
  if G.garden.nectar < cost then
    G.toast = { text = t("toast_need_nectar", { n = cost }), t = 0 }
    Sound.play("poof", 0.8)
    return false
  end
  G.garden.nectar = G.garden.nectar - cost
  G.garden[key] = G.garden[key] + 1
  G.toast = { text = t("toast_bought_" .. key, {
    s = string.format("%.0f", Idle.ripenTime(G.garden.speed)), k = Idle.neighbours(G.garden.spread),
    y = G.garden.yield }), t = 0 }
  Sound.play("bloom", 1.25)
  markDirty()
  return true
end

-- A hint names the next cross of the quest's recipe chain; it stays until that cross is grown.
local function buyHint()
  local q = G.garden.quest
  if not questActive() or q.hint then return false end
  local cost = config.idle.hint_cost
  if G.garden.nectar < cost then
    G.toast = { text = t("toast_need_nectar", { n = cost }), t = 0 }
    Sound.play("poof", 0.8)
    return false
  end
  local step = Idle.hintStep(G.brain, G.garden, G.questChain)
  if not step then
    G.toast = { text = t("toast_hint_cold"), t = 0 }
    Sound.play("poof", 0.8)
    return false
  end
  G.garden.nectar = G.garden.nectar - cost
  q.hint = { step[1], step[2], step[3] }
  Sound.play("pick", 1.2)
  markDirty()
  return true
end

local function doReset()
  local hard = G.garden.hard
  local fresh = freshGarden(hard)
  local ok, err = Save.write(fresh, G.brain)
  if not ok then saveFailed(err); return end
  G.garden = fresh
  syncRecent()
  refreshProgress()
  G.items, G.merges, G.banners, G.newSet = {}, {}, {}, {}
  G.drifts, G.driftKeys, G.nectarLog = {}, {}, {}
  G.genCache, G.usesCache, G.flash, G.pendingMilestone = {}, {}, {}, nil
  G.questChain, G.questBest, G.questBlocked = nil, nil, nil
  G.recipeVersion = G.recipeVersion + 1
  G.drag, G.dropTarget, G.hoverKey, G.lastClick = nil, nil, nil, { t = -1 }
  G.layoutDirty = true
  G.scroll, G.scrollTarget, G.search = 0, 0, ""
  G.rings, G.floaters, G.shake, Petals.list = {}, {}, 0, {}
  G.toast = { text = t("toast_reset"), t = 0 }
  G.saveTimer, G.saveError = nil, nil
end

local function pressButton(key)
  if key == "clear" then
    Game.settleMerges()
    for _, it in ipairs(G.items) do Petals.burst(it.x, it.y, 4, nil, 120) end
    G.items, G.merges, G.drifts, G.driftKeys = {}, {}, {}, {}
    G.toast = { text = t("toast_cleared"), t = 0 }
    Sound.play("poof")
    markDirty()
  elseif key == "tidy" then
    tidy()
    Sound.play("drop")
  elseif key == "mute" then
    Sound.muted = not Sound.muted
    G.garden.muted = Sound.muted
    Sound.play("pick")
    markDirty()
  elseif key == "reset" then
    Game.cancelDrag()
    G.dialog = { kind = "reset", selected = 1 }
  elseif key == "mode" then
    Game.setHard(not G.garden.hard)
    Sound.play("bloom", G.garden.hard and 0.8 or 1.1)
  elseif key == "help" then
    Game.openHelp()
  end
end

-- Public API ------------------------------------------------------------------------------

-- Loads the normal or hard-mode garden (`hard` nil = whichever was played last).
function Game.init(brain, hard)
  if hard == nil then
    local err
    hard, err = Save.readHard()
    assert(not err, t("save_load_failed", { detail = tostring(err) }))
  end
  local settings, settingsErr, settingsRecovered = Settings.read()
  assert(settings, t("save_load_failed", { detail = tostring(settingsErr) }))
  G = {
    brain = brain, settings = settings, time = 0, items = {}, merges = {}, banners = {},
    drifts = {}, driftKeys = {}, nectarLog = {}, shopK = settings.shopOpen and 1 or 0,
    widthCache = {}, iconCache = {}, truncCache = {}, newSet = {}, kinCache = {},
    genCache = {}, usesCache = {}, recipeVersion = 0, windowVersion = 0,
    rings = {}, floaters = {}, flash = {}, shake = 0,
    search = "", scroll = 0, scrollTarget = 0, layoutDirty = true, cells = {}, contentH = 0,
    saveTimer = nil, hoverTime = 0, hoverKey = nil, lastClick = { t = -1 },
  }
  Petals.reducedMotion = settings.reducedMotion
  local saved, err, recovered = Save.read(brain, hard)
  assert(not err, t("save_load_failed", { detail = tostring(err) }))
  if recovered or settingsRecovered then G.saveNotice = t("save_recovered"); print(G.saveNotice) end
  if saved then
    G.garden = saved
    local list, known = {}, {}
    for id = 1, config.start_count do
      list[#list + 1] = id
      known[id] = true
    end
    for _, id in ipairs(saved.discovered) do
      if not known[id] then
        known[id] = true
        list[#list + 1] = id
      end
    end
    saved.discovered, saved.known = list, known
    if hard then
      local recent = {}
      for _, id in ipairs(saved.recent) do
        if known[id] then recent[#recent + 1] = id end
      end
      if #recent == 0 then
        for i = math.max(1, #list - config.hard.window + 1), #list do recent[#recent + 1] = list[i] end
      end
      while #recent > config.hard.window do table.remove(recent, 1) end
      saved.recent = recent
    else
      saved.recent = nil
    end
    Sound.muted = saved.muted
    for _, it in ipairs(saved.items) do
      if known[it.id] then
        local item = newItem(it.id, it.x, it.y, false)
        item.ripe = it.ripe or 0
        clampItem(item)
      end
    end
  else
    G.garden = freshGarden(hard)
  end
  syncRecent()
  G.garden.questsDone = G.garden.questsDone or 0
  local q = G.garden.quest
  if q and G.garden.known[q.target] then q.done = true end
  if q and q.hint and G.garden.known[q.hint[3]] then q.hint = nil end
  G.questChain = q and G.garden.questChain or nil
  refreshQuestBest()
  refreshProgress()
  G.dots = nil
  return G
end

-- Switches between the normal and hard-mode gardens, each with its own save.
function Game.setHard(hard)
  hard = hard and true or false
  if (G.garden.hard or false) == hard then return end
  Game.cancelDrag()
  if not Game.save() then return false end
  local ok, err = Save.writeHard(hard)
  if not ok then saveFailed(err); return false end
  local keep = { iconCache = G.iconCache, atlas = G.atlas, widthCache = G.widthCache,
    truncCache = G.truncCache, kinCache = G.kinCache, time = G.time }
  local muted = Sound.muted
  Game.init(G.brain, hard)
  for k, v in pairs(keep) do G[k] = v end
  Sound.muted, G.garden.muted = muted, muted
  G.toast = { text = hard and t("toast_hard_on", { n = config.hard.window }) or t("toast_hard_off"), t = 0 }
  return true
end

function Game.state() return G end
function Game.buttons() return buttons() end

function Game.usable(id) return usable(id) end

function Game.progressText()
  local hard = G.garden.hard
  if G.untried == 0 then
    return hard and t("progress_hard_stuck") or t("progress_exhausted")
  elseif G.untried == 1 then
    return hard and t("progress_hard_last") or t("progress_last")
  elseif #G.garden.discovered == G.brain.count then
    return t("progress_complete", { n = G.untried })
  end
  return hard and t("progress_hard_remaining", { n = G.untried, window = config.hard.window })
    or t("progress_remaining", { n = G.untried })
end

function Game.save()
  if not G or not G.garden then return true end
  Game.settleMerges()
  local items = {}
  for _, it in ipairs(G.items) do
    local copy = { id = it.id, x = it.tx or it.x, y = it.ty or it.y, w = it.w, h = it.h, ripe = it.ripe }
    clampItem(copy)
    items[#items + 1] = copy
  end
  G.garden.items = items
  local ok, err = Save.write(G.garden, G.brain)
  if ok then ok, err = Settings.write(G.settings) end
  if not ok then
    saveFailed(err)
    G.saveTimer = 5
    return false
  end
  G.saveTimer, G.saveError, G.saveNotice = nil, nil, nil
  return true
end

function Game.settleMerges()
  while #G.merges > 0 do finishMerge(table.remove(G.merges)) end
end

function Game.cancelDrag()
  if not G then return end
  local d = G.drag
  if not d then return end
  if d.fromVault then removeItem(d.item) else
    d.item.x, d.item.y = d.sx - d.ox, d.sy - d.oy
    clampItem(d.item)
  end
  G.drag, G.dropTarget, G.dropBlocked = nil, nil, false
end

function Game.openHelp(welcome)
  Game.cancelDrag()
  G.hoverKey = nil
  G.dialog = { kind = welcome and "welcome" or "help", selected = 1 }
end

function Game.dialogSpec()
  if G.dialog.kind == "reset" then
    return { title = t("reset_title"), body = t("reset_body", {
      mode = G.garden.hard and t("btn_mode_hard") or t("btn_mode_normal"),
      n = #G.garden.discovered, quests = G.garden.questsDone,
    }), buttons = {
      { key = "close", label = t("btn_cancel") },
      { key = "confirm_reset", label = t("btn_reset_garden"), danger = true },
    } }
  end
  return { title = t(G.dialog.kind == "welcome" and "welcome_title" or "help_title"),
    body = t("help_body", { n = config.hard.window, idle = config.idle.unlock }), buttons = {
      { key = "close", label = t(G.dialog.kind == "welcome" and "btn_start" or "btn_resume") },
      { key = "motion", label = t(G.settings.reducedMotion and "motion_reduced" or "motion_full") },
      { key = "mute", label = t(Sound.muted and "btn_unmute" or "btn_mute") },
      { key = "fullscreen", label = t("btn_fullscreen") },
    } }
end

local function activateDialog(index)
  local b = Game.dialogSpec().buttons[index]
  if b.key == "close" then
    if G.dialog.kind ~= "reset" then G.settings.helpSeen = true; markDirty() end
    G.dialog = nil
  elseif b.key == "confirm_reset" then
    G.dialog = nil
    doReset()
  elseif b.key == "motion" then
    G.settings.reducedMotion = not G.settings.reducedMotion
    Petals.reducedMotion = G.settings.reducedMotion
    G.rings, G.floaters, G.shake, Petals.list = {}, {}, 0, {}
    markDirty()
  elseif b.key == "fullscreen" then
    local ok, err = love.window.setFullscreen(not love.window.getFullscreen(), "desktop")
    if not ok then
      G.toast = { text = t("fullscreen_failed"), t = 0 }
      print(t("save_error_detail", { detail = tostring(err) }))
    end
  else
    pressButton(b.key)
  end
end

function Game.focus(focused)
  if not focused then Game.cancelDrag(); Game.save() end
end

-- Programmatic combine (used by self-test / screenshot mode).
function Game.combineIds(a, b)
  local ia = newItem(a, 200, 300, false)
  local ib = newItem(b, 260, 300, false)
  startMerge(ia, ib)
  local m = table.remove(G.merges)
  finishMerge(m)
  return G.items[#G.items].id
end

-- Keyboard flow: type to search, Enter plants the best match and clears the query.
function Game.plantTopMatch()
  if G.layoutDirty then relayout() end
  local c = G.cells[1]
  if not c then
    Sound.play("poof", 0.8)
    return nil
  end
  if not usable(c.id) then
    refuseWilted()
    return nil
  end
  local x, y = freeSpot(c.id)
  local item = newItem(c.id, x, y, true)
  G.newSet[c.id] = nil
  G.search, G.layoutDirty, G.scrollTarget = "", true, 0
  Sound.play("drop")
  markDirty()
  return item
end

function Game.spawn(id, x, y)
  local item = newItem(id, x, y, true)
  clampItem(item)
  return item
end

-- Quest hooks for the self-test: roll a new quest, and the quest card's geometry (with .button).
function Game.rollQuest() return rollQuest() end
function Game.questCard() return questGeometry() end

-- Pollen drift hooks for the self-test: the nectar panel's geometry (with .buttons) and purchases.
function Game.idlePanel() return idleGeometry() end
function Game.shop() return shopGeometry() end
function Game.buyUpgrade(key) return buyUpgrade(key) end
function Game.buyHint() return buyHint() end

-- A new UI scale means new fonts and icon density, so measured and rendered caches go.
local function syncScale()
  if not theme.rescale() then return false end
  G.widthCache, G.truncCache, G.iconCache, G.atlas, G.sgCache = {}, {}, {}, nil, nil
  for _, it in ipairs(G.items) do it.w = chipWidth(it.id) end
  G.layoutDirty, G.dots = true, nil
  return true
end

function Game.resize()
  syncScale()
  G.layoutDirty = true
  G.dots = nil
  for _, it in ipairs(G.items) do clampItem(it) end
end

local function itemAt(mx, my)
  for i = #G.items, 1, -1 do
    local it = G.items[i]
    if not it.merging and it ~= (G.drag and G.drag.item) and within(mx, my, it.x - it.w / 2, it.y - it.h / 2, it.w, it.h) then
      return it, i
    end
  end
end

local function cellAt(mx, my)
  local sg = sidebarGeometry()
  if not within(mx, my, sg.innerX, sg.gridY, sg.innerW, sg.gridH) then return nil end
  local ly = my - sg.gridY + G.scroll
  local lx = mx - sg.innerX
  for _, c in ipairs(G.cells) do
    if within(lx, ly, c.x, c.y, c.w, CHIP_H) then return c end
  end
end

local function dropTarget(item)
  local best, bestArea = nil, 0
  for i = #G.items, 1, -1 do
    local o = G.items[i]
    if o ~= item and not o.merging then
      local ox = math.min(item.x + item.w / 2, o.x + o.w / 2) - math.max(item.x - item.w / 2, o.x - o.w / 2)
      local oy = math.min(item.y + item.h / 2, o.y + o.h / 2) - math.max(item.y - item.h / 2, o.y - o.h / 2)
      if ox > 6 and oy > 6 and ox * oy > bestArea then best, bestArea = o, ox * oy end
    end
  end
  return best
end

function Game.update(dt)
  G.time = G.time + dt
  if syncScale() then
    for _, it in ipairs(G.items) do clampItem(it) end
  end
  local W, H, cw = layoutMetrics()
  if G.layoutDirty or G.layoutW ~= W or G.layoutH ~= H then relayout() end

  G.scrollTarget = clamp(G.scrollTarget, 0, maxScroll())
  G.scroll = G.settings.reducedMotion and G.scrollTarget or lerp(G.scroll, G.scrollTarget, 1 - math.exp(-18 * dt))

  if not G.garden.quest and G.questBlocked ~= G.recipeVersion + G.windowVersion
      and #G.garden.discovered < G.brain.count then
    rollQuest()
  end

  local mx, my = mousePos()
  if G.drag then
    local it = G.drag.item
    local nx, ny = mx - G.drag.ox, my - G.drag.oy
    local vx = (nx - it.x) / math.max(dt, 1e-3)
    it.x, it.y = nx, ny
    it.rot = G.settings.reducedMotion and 0 or lerp(it.rot, clamp(vx * 0.00012, -0.25, 0.25), 1 - math.exp(-12 * dt))
    if math.abs(mx - G.drag.sx) + math.abs(my - G.drag.sy) > 4 then G.drag.moved = true end
    G.dropTarget = (mx < cw) and dropTarget(it) or nil
    G.dropBlocked = G.dropTarget ~= nil and not (usable(it.id) and usable(G.dropTarget.id))
  else
    G.dropTarget, G.dropBlocked = nil, false
  end

  for _, it in ipairs(G.items) do
    if it ~= (G.drag and G.drag.item) then
      it.rot = lerp(it.rot, 0, 1 - math.exp(-10 * dt))
    end
    if it.tx then
      local k = G.settings.reducedMotion and 1 or 1 - math.exp(-12 * dt)
      it.x, it.y = lerp(it.x, it.tx, k), lerp(it.y, it.ty, k)
      if math.abs(it.x - it.tx) + math.abs(it.y - it.ty) < 0.5 then it.tx, it.ty = nil, nil end
    end
  end

  for i = #G.merges, 1, -1 do
    local m = G.merges[i]
    m.t = G.settings.reducedMotion and MERGE_TIME or m.t + dt
    local k = easeOutCubic(math.min(1, m.t / MERGE_TIME))
    m.a.x, m.a.y = lerp(m.ax, m.mx, k), lerp(m.ay, m.my, k)
    m.b.x, m.b.y = lerp(m.bx, m.mx, k), lerp(m.by, m.my, k)
    m.a.shrink, m.b.shrink = 1 - 0.5 * k, 1 - 0.5 * k
    if m.t >= MERGE_TIME then
      table.remove(G.merges, i)
      finishMerge(m)
    end
  end
  updateDrift(dt)

  local b = G.banners[1]
  if b then
    if (b.milestone or b.quest or b.idle) and not b.started then
      b.started = true
      Sound.play("fanfare", 1)
      local _, _, gw = layoutMetrics()
      for i = 1, 6 do Petals.burst(gw * i / 7, -10, 14, nil, 380) end
    end
    -- A backlog of discoveries plays faster so banners never lag far behind the garden.
    b.t = b.t + dt * math.min(3, 1 + 0.75 * (#G.banners - 1))
    if b.t > BANNER_TIME then table.remove(G.banners, 1) end
  end
  for i = #G.rings, 1, -1 do
    local r = G.rings[i]
    r.t = r.t + dt
    if r.t > RING_TIME then table.remove(G.rings, i) end
  end
  for i = #G.floaters, 1, -1 do
    local f = G.floaters[i]
    f.t = f.t + dt
    if f.t > FLOAT_TIME then table.remove(G.floaters, i) end
  end
  G.shake = G.shake * math.exp(-9 * dt)
  if G.shake < 0.05 then G.shake = 0 end
  if G.toast then
    G.toast.t = G.toast.t + dt
    if G.toast.t > 2 then G.toast = nil end
  end

  -- The upgrade shop slides toward its open or closed position.
  local shopTarget = (G.settings.shopOpen and Idle.unlocked(G.garden)) and 1 or 0
  G.shopK = G.settings.reducedMotion and shopTarget or lerp(G.shopK, shopTarget, 1 - math.exp(-16 * dt))
  if math.abs(G.shopK - shopTarget) < 0.002 then G.shopK = shopTarget end
  local shopCovers = G.shopK > 0 and G.settings.shopOpen

  -- Tooltip hover tracking
  local key
  if not G.drag and not G.dialog then
    local it = itemAt(mx, my)
    if it then
      key = it
    elseif mx >= cw and not shopCovers then
      local c = cellAt(mx, my)
      if c then
        key = c.id
        if G.newSet[c.id] then G.newSet[c.id] = nil end
      end
    end
  end
  if key ~= G.hoverKey then G.hoverKey, G.hoverTime = key, 0 else G.hoverTime = G.hoverTime + dt end

  Petals.update(dt, W, H)

  if G.saveTimer then
    G.saveTimer = G.saveTimer - dt
    if G.saveTimer <= 0 then Game.save() end
  end
end

-- Input -----------------------------------------------------------------------------------

function Game.mousepressed(mx, my, button)
  mx, my = mx / theme.scale, my / theme.scale
  if G.dialog then
    if button == 1 then
      local index = Dialog.hit(Game.dialogSpec(), mx, my)
      if index then activateDialog(index) end
    end
    return
  end
  local _, _, cw = layoutMetrics()
  local shop = shopGeometry()
  if button == 1 then
    -- The shop tab sits above garden chips; an open shop covers the vault.
    if shop and within(mx, my, shop.tab.x, shop.tab.y, shop.tab.w, shop.tab.h) then
      toggleShop()
      return
    end
    if shop and shop.open and mx >= cw then
      -- The whole packet buys, not only its price sticker.
      for _, row in ipairs(shop.rows) do
        if row.button.cost and within(mx, my, row.x, row.y, row.w, row.h) then buyUpgrade(row.key) end
      end
      return
    end
    for _, b in ipairs(buttons()) do
      if within(mx, my, b.x, b.y, b.w, b.h) then
        pressButton(b.key)
        return
      end
    end
    local card = questRect()
    if card and not itemAt(mx, my) then
      -- Minimized, the whole card expands it; expanded, only its corner toggle minimizes it.
      local tg = card.min and card or card.toggle
      if within(mx, my, tg.x, tg.y, tg.w, tg.h) then
        toggleQuestCard()
        return
      end
      local qb = card.button
      if qb and within(mx, my, qb.x, qb.y, qb.w, qb.h) then
        pressQuestButton()
        return
      end
      local hb = card.hint
      if hb and within(mx, my, hb.x, hb.y, hb.w, hb.h) then
        buyHint()
        return
      end
    end
    if mx >= cw then
      local sg = sidebarGeometry()
      local sortW = (sg.innerW - 12) / 2
      if within(mx, my, sg.innerX, sg.sortY, sortW, 34) then
        G.garden.sort = "time"; G.layoutDirty = true; Sound.play("pick"); markDirty(); return
      elseif within(mx, my, sg.innerX + sortW + 12, sg.sortY, sortW, 34) then
        G.garden.sort = "name"; G.layoutDirty = true; Sound.play("pick"); markDirty(); return
      end
      local c = cellAt(mx, my)
      if c and not usable(c.id) then
        refuseWilted()
      elseif c then
        local cx = sg.innerX + c.x + c.w / 2
        local cy = sg.gridY + c.y - G.scroll + CHIP_H / 2
        local item = newItem(c.id, cx, cy, false)
        G.newSet[c.id] = nil
        G.drag = { item = item, ox = mx - cx, oy = my - cy, sx = mx, sy = my, fromVault = true }
        Sound.play("pick")
      end
      return
    end
    local it, idx = itemAt(mx, my)
    if it then
      table.remove(G.items, idx)
      table.insert(G.items, it)
      it.tx, it.ty = nil, nil
      if G.lastClick.item == it and G.time - G.lastClick.t < 0.35 then
        local clone = newItem(it.id, it.x + 26, it.y + 26, true)
        clampItem(clone)
        Sound.play("pop", 1.3)
        G.lastClick = { t = -1 }
        markDirty()
        return
      end
      G.lastClick = { item = it, t = G.time }
      G.drag = { item = it, ox = mx - it.x, oy = my - it.y, sx = mx, sy = my }
      Sound.play("pick")
    end
  elseif button == 2 then
    local it = itemAt(mx, my)
    if it then
      poof(it)
      removeItem(it)
      markDirty()
    end
  end
end

function Game.mousereleased(mx, my, button)
  if button ~= 1 or not G.drag then return end
  mx, my = mx / theme.scale, my / theme.scale
  local _, _, cw = layoutMetrics()
  local d = G.drag
  G.drag = nil
  local item = d.item
  if d.fromVault and not d.moved then
    -- A simple click on a vault chip plants it somewhere free in the garden.
    item.x, item.y = freeSpot(item.id)
    item.born = G.time
    Sound.play("drop")
    markDirty()
    return
  end
  if mx >= cw then
    poof(item)
    removeItem(item)
    markDirty()
    return
  end
  local target = dropTarget(item)
  if target and not (usable(item.id) and usable(target.id)) then
    clampItem(item)
    addFloater(target.x, target.y - CHIP_H, t("float_wilted"))
    refuseWilted()
  elseif target then
    startMerge(item, target)
  else
    clampItem(item)
    Sound.play("drop")
  end
  markDirty()
end

function Game.wheelmoved(_, dy)
  if G.dialog then return end
  local mx = mousePos()
  local _, _, cw = layoutMetrics()
  if mx >= cw and not G.settings.shopOpen then
    G.scrollTarget = clamp(G.scrollTarget - dy * 60, 0, maxScroll())
  end
end

local function appendSearch(text)
  text = text:gsub("[%c]", "")
  local length = utf8.len(text)
  if not length then G.toast = { text = t("search_invalid"), t = 0 }; return end
  local combined = G.search .. text
  local cut = utf8.offset(combined, 97)
  G.search = cut and combined:sub(1, cut - 1) or combined
  G.layoutDirty, G.scrollTarget = true, 0
end

function Game.textinput(text)
  if G.dialog or love.keyboard.isDown("lgui", "rgui", "lctrl", "rctrl") then return end
  appendSearch(text)
  -- Searching shows the vault, so typing closes the upgrade shop over it.
  if G.search ~= "" and G.settings.shopOpen then toggleShop() end
end

function Game.keypressed(key, isrepeat)
  if G.dialog then
    if key == "escape" then activateDialog(1)
    elseif key == "tab" or key == "right" or key == "down" or key == "left" or key == "up" then
      local back = key == "left" or key == "up" or (key == "tab" and love.keyboard.isDown("lshift", "rshift"))
      local count = #Game.dialogSpec().buttons
      G.dialog.selected = (G.dialog.selected - 1 + (back and -1 or 1)) % count + 1
    elseif (key == "return" or key == "kpenter" or key == "space") and not isrepeat then
      activateDialog(G.dialog.selected)
    end
    return
  end
  local cmd = love.keyboard.isDown("lgui", "rgui", "lctrl", "rctrl")
  if key == "f1" then
    Game.openHelp()
  elseif key == "backspace" then
    if cmd then
      G.search = ""
    else
      local off = utf8.offset(G.search, -1)
      if off then G.search = G.search:sub(1, off - 1) end
    end
    G.layoutDirty = true
  elseif key == "escape" then
    -- Escape first cancels a drag or clears the search; otherwise it closes the shop.
    if not G.drag and G.search == "" and G.settings.shopOpen then toggleShop() end
    Game.cancelDrag()
    G.search = ""
    G.layoutDirty = true
  elseif (key == "return" or key == "kpenter") and G.search ~= "" then
    Game.plantTopMatch()
  elseif key == "v" and cmd then
    appendSearch(love.system.getClipboardText() or "")
  end
end

-- Drawing ---------------------------------------------------------------------------------

local function drawChip(id, cx, cy, opts)
  opts = opts or {}
  local w = opts.w or chipWidth(id)
  local h = CHIP_H
  lg.push()
  lg.translate(cx, cy)
  if opts.rot and opts.rot ~= 0 then lg.rotate(opts.rot) end
  local s = opts.scale or 1
  if s ~= 1 then lg.scale(s, s) end
  local lift = opts.lift or 0
  theme.card(-w / 2 - lift, -h / 2 - lift, w, h, opts.fill or theme.white,
    { shadow = 4 + lift * 2, radius = h / 2, border = 2.5 })
  local x0 = -w / 2 - lift
  if opts.ripe then
    -- Pollen drift: a ring fills around the flower as it ripens and glows once ripe.
    local cx, cy, r = x0 + PAD - 3 + ICON_SIZE / 2, -lift, ICON_SIZE / 2 + 1.5
    lg.setLineWidth(3)
    if opts.ripe >= 1 then
      local pulse = 0.5 + 0.5 * math.sin(animationTime() * 5)
      theme.color(theme.yellow, 0.35 + 0.25 * pulse)
      lg.circle("fill", cx, cy, r + 1)
      theme.color(theme.orange)
      lg.circle("line", cx, cy, r)
    else
      theme.color(theme.ink, 0.1)
      lg.circle("line", cx, cy, r)
      if opts.ripe > 0 then
        theme.color(theme.green)
        lg.arc("line", "open", cx, cy, r, -math.pi / 2, -math.pi / 2 + opts.ripe * math.pi * 2)
      end
    end
  end
  drawIcon(id, x0 + PAD - 3, -ICON_SIZE / 2 - lift)
  local tier = tierOf(id)
  local gem = tier > 1 and GEM_W or 0
  if gem > 0 then
    local spin = tier >= #config.rarity and animationTime() * 1.5 or 0
    drawGem(tier, w / 2 - lift - PAD - 4, -lift, spin)
  end
  theme.color(opts.textColor or theme.ink)
  lg.setFont(theme.fonts.chip)
  local textX = x0 + PAD + ICON_R * 2 + ICON_GAP
  local name = fittedName(id, w - (textX - x0) - PAD - gem)
  lg.print(name, math.floor(textX), math.floor(-theme.fonts.chip:getHeight() / 2 - lift))
  if opts.dim then
    theme.color(theme.paper, 0.62)
    lg.rectangle("fill", -w / 2 - lift, -h / 2 - lift, w, h, h / 2, h / 2)
  end
  local sticker = opts.wilting and t("sticker_wilting") or (opts.isNew and t("sticker_new"))
  if sticker then
    lg.push()
    lg.translate(w / 2 - 18 - lift, -h / 2 - lift)
    lg.rotate(0.12)
    local sw = theme.fonts.sticker:getWidth(sticker) + 12
    local fill = opts.wilting and theme.orange or theme.pink
    if opts.wilting then lg.translate(math.min(0, 18 - sw / 2), 0) end
    theme.card(-sw / 2, -10, sw, 20, fill, { shadow = 2, radius = 6, border = 2 })
    theme.color(theme.white)
    lg.setFont(theme.fonts.sticker)
    lg.print(sticker, math.floor(-sw / 2 + 6), -9)
    lg.pop()
  end
  lg.pop()
end

local decoStyles = {
  { petals = 8, petal = theme.pink, inner = theme.yellow, center = theme.orange, length = 1.1, width = 0.42, layered = true, spin = 0 },
  { petals = 6, petal = theme.yellow, inner = theme.white, center = theme.violet, length = 1.0, width = 0.5, layered = true, spin = 0.4 },
  { petals = 12, petal = theme.violet, inner = theme.sky, center = theme.yellow, length = 1.2, width = 0.28, layered = false, spin = 1 },
  { petals = 5, petal = theme.sky, inner = theme.white, center = theme.pink, length = 1.0, width = 0.55, layered = false, spin = 2 },
}

local function drawBackground(W, H, cw)
  theme.color(theme.paper)
  lg.rectangle("fill", -20, -20, W + 40, H + 40) -- bleed so screen shake never shows an edge
  if not G.dots then
    G.dots = {}
    for x = 14, W, 28 do
      for y = 14, H, 28 do G.dots[#G.dots + 1] = x; G.dots[#G.dots + 1] = y end
    end
  end
  theme.color(theme.dot)
  lg.setPointSize(3 * lg.getDPIScale() * theme.scale)
  lg.points(G.dots)

  local tm = animationTime()
  -- Stems for the corner bloom
  theme.color(theme.green)
  lg.setLineWidth(14)
  lg.line(cw * 0.95, H + 20, cw * 0.91, H - 200)
  theme.color(theme.ink)
  lg.setLineWidth(3)
  Flower.draw(decoStyles[1], -10, H + 10, 230, tm * 0.05, 4)
  Flower.draw(decoStyles[2], cw * 0.91, H - 215, 90, -tm * 0.12, 4)
  Flower.draw(decoStyles[3], cw - 30, 60, 150, tm * 0.04, 4)
  Flower.draw(decoStyles[4], cw * 0.58, -40, 80, -tm * 0.08, 3.5)
end

local function drawHeader()
  theme.shadowText(t("title"), theme.fonts.hero, 30, 18, theme.pink, 5)
  local hard = G.garden.hard
  local sub = hard and t("subtitle_hard", { n = config.hard.window }) or t("subtitle")
  local fill = hard and theme.violet or theme.yellow
  lg.setFont(theme.fonts.body)
  local sw = theme.fonts.body:getWidth(sub) + 20
  lg.push()
  lg.translate(34, 92)
  lg.rotate(-0.025)
  theme.card(0, 0, sw, 28, fill, { shadow = 3, radius = 4, border = 2.5 })
  theme.color(theme.onColor(fill))
  lg.print(sub, 10, 4)
  lg.pop()
end

local function drawButtons()
  local mx, my = mousePos()
  for _, b in ipairs(buttons()) do
    local hover = within(mx, my, b.x, b.y, b.w, b.h)
    local down = hover and love.mouse.isDown(1)
    local off = down and 3 or (hover and -2 or 0)
    theme.card(b.x + off, b.y + off, b.w, b.h, b.fill, { shadow = math.max(0, 5 - off), radius = 10 })
    theme.color(b.text)
    lg.setFont(theme.fonts.button)
    lg.print(b.label, math.floor(b.x + off + 16), math.floor(b.y + off + (b.h - theme.fonts.button:getHeight()) / 2))
  end
end

local function fitText(font, text, maxW)
  if font:getWidth(text) <= maxW then return text end
  local ell = t("ellipsis")
  while #text > 1 and font:getWidth(text .. ell) > maxW do
    text = text:sub(1, (utf8.offset(text, -1) or #text) - 1)
  end
  return text .. ell
end

local function drawSticker(label, fill, cx, cy, rot)
  local lw = theme.fonts.sticker:getWidth(label) + 18
  lg.push()
  lg.translate(cx, cy)
  lg.rotate(rot)
  theme.card(-lw / 2, -12, lw, 26, fill, { shadow = 3, radius = 6, border = 2.5 })
  theme.color(theme.onColor(fill))
  lg.setFont(theme.fonts.sticker)
  lg.print(label, math.floor(-lw / 2 + 9), -9)
  lg.pop()
end

-- Corner button: a minus when expanded, a plus when minimized (where the whole card is the target).
local function drawQuestToggle(g)
  local b = g.toggle
  local area = g.min and g or b
  local mx, my = mousePos()
  local hover = within(mx, my, area.x, area.y, area.w, area.h)
  local off = (hover and love.mouse.isDown(1)) and 2 or (hover and -1 or 0)
  theme.card(b.x + off, b.y + off, b.w, b.h, hover and theme.yellow or theme.white,
    { shadow = math.max(0, 3 - off), radius = 7, border = 2 })
  theme.color(theme.ink)
  lg.setLineWidth(3)
  local cx, cy = b.x + off + b.w / 2, b.y + off + b.h / 2
  lg.line(cx - 6, cy, cx + 6, cy)
  if g.min then lg.line(cx, cy - 6, cx, cy + 6) end
end

local function drawWarmthChip(label, fill, x, y)
  local lw = theme.fonts.sticker:getWidth(label) + 14
  theme.card(x, y, lw, 22, fill, { shadow = 2, radius = 5, border = 2 })
  theme.color(theme.onColor(fill))
  lg.setFont(theme.fonts.sticker)
  lg.print(label, x + 7, y + 3)
end

local function drawQuest()
  local q = G.garden.quest
  if not q and not G.questBlocked then return end
  local g = questGeometry()
  local small = theme.fonts.small
  theme.card(g.x, g.y, g.w, g.h, (q and q.done) and theme.green or theme.cream, { shadow = 5, radius = 14 })
  local label = (q and q.done) and t("quest_complete_label") or t("quest_label", { n = G.garden.questsDone + 1 })
  drawSticker(label, (q and q.done) and theme.pink or theme.violet,
    g.x + 26 + theme.fonts.sticker:getWidth(label) / 2, g.y + 2, -0.05)
  drawQuestToggle(g)
  local rowY = g.toggle.y + g.toggle.h / 2 -- vertical centre of the minimized row
  if not q then
    lg.setFont(small)
    theme.color(theme.ink, 0.8)
    if g.min then
      local text = fitText(small, t("quest_none_short"), g.toggle.x - g.x - 24)
      lg.print(text, g.x + 16, math.floor(rowY - small:getHeight() / 2))
    else
      lg.printf(t("quest_none"), g.x + 16, g.y + 24, g.toggle.x - g.x - 24, "left")
    end
    return
  end

  local s = q.done and 1 or (G.questBest and G.questBest.s or 0)
  local frac, level = Quest.warmth(s)
  local def = config.quest.warmth[level]
  local fill = theme[def.color] or theme.pink
  local wl = t("warmth_" .. def.key)
  local lw = theme.fonts.sticker:getWidth(wl) + 14
  G.questFrac = lerp(G.questFrac or frac, frac, 0.12)
  local style = Flower.styleFor(G.brain, q.target)
  local heading = theme.fonts.heading

  if g.min then
    Flower.draw(style, g.x + 30, rowY, 14, animationTime() * 0.5, 2)
    local chipX = g.toggle.x - 10 - lw
    drawWarmthChip(wl, fill, chipX, rowY - 11)
    lg.setFont(heading)
    theme.color(theme.ink)
    lg.print(fitText(heading, G.brain:name(q.target), chipX - g.x - 62), g.x + 52,
      math.floor(rowY - heading:getHeight() / 2))
    return
  end

  Flower.draw(style, g.x + 38, g.y + 52, 22, animationTime() * 0.5, 2.5)
  lg.setFont(small)
  theme.color(theme.ink, 0.7)
  lg.print(q.done and t("quest_goal_done") or t("quest_goal"), g.x + 72, g.y + 22)
  lg.setFont(heading)
  theme.color(theme.ink)
  lg.print(fitText(heading, G.brain:name(q.target), g.w - 88), g.x + 72, g.y + 36)

  local bx, by = g.x + 16, g.y + 82
  local bw = g.w - 32 - lw - 8
  theme.card(bx, by, bw, 16, theme.white, { shadow = 0, radius = 8, border = 2 })
  theme.color(fill)
  lg.rectangle("fill", bx + 2, by + 2, math.max(0, (bw - 4) * G.questFrac), 12, 6, 6)
  drawWarmthChip(wl, fill, bx + bw + 8, by - 3)

  lg.setFont(small)
  theme.color(theme.ink, 0.8)
  local line
  if q.done then
    line = t("quest_found", { n = q.crosses, par = q.par })
  elseif q.hint then
    line = fitText(small, t("quest_hint", { a = G.brain:name(q.hint[1]), b = G.brain:name(q.hint[2]) }), g.w - 32)
  else
    local closest = G.questBest and G.brain:name(G.questBest.id) or ""
    line = fitText(small, t("quest_closest", { name = closest }), g.w - 32)
  end
  if q.hint and not q.done then theme.color(theme.violet) end
  lg.print(line, g.x + 16, g.y + 106)
  theme.color(theme.ink, 0.8)
  if not q.done then
    local room = (g.hint or g.button).x - g.x - 24
    local crosses = t(g.hint and "quest_crosses_short" or "quest_crosses", { n = q.crosses, par = q.par })
    lg.print(fitText(small, crosses, room), g.x + 16, g.y + g.h - 32)
  end

  local mx, my = mousePos()
  for _, b in ipairs({ g.button, g.hint or false }) do
    if b then
      local live = b ~= g.hint or b.afford
      local hover = live and within(mx, my, b.x, b.y, b.w, b.h)
      local off = (hover and love.mouse.isDown(1)) and 2 or (hover and -1 or 0)
      local fill = (b.done or (b == g.hint and b.afford)) and theme.yellow or theme.white
      theme.card(b.x + off, b.y + off, b.w, b.h, fill, { shadow = math.max(0, 3 - off), radius = 7, border = 2 })
      theme.color(theme.ink, live and 1 or 0.45)
      lg.setFont(theme.fonts.sticker)
      lg.print(b.label, math.floor(b.x + off + 11), math.floor(b.y + off + (b.h - theme.fonts.sticker:getHeight()) / 2))
    end
  end
end

-- A small honeycomb cell marks nectar.
local function drawHoney(x, y, r)
  local pts = {}
  for i = 0, 5 do
    local a = math.pi / 6 + i * math.pi / 3
    pts[#pts + 1], pts[#pts + 2] = x + math.cos(a) * r, y + math.sin(a) * r
  end
  theme.color(theme.yellow)
  lg.polygon("fill", pts)
  theme.color(theme.ink)
  lg.setLineWidth(2)
  lg.polygon("line", pts)
  theme.color(theme.orange)
  lg.circle("fill", x, y, r * 0.35)
end

-- Upgrade icons for the shop's badges, drawn around (x, y) in `color`: a bolt (speed), a node
-- with three branches (spread), a drop (yield), two links (chain), crossing arrows (shuffle).
local function drawUpgradeIcon(key, x, y, color)
  lg.push()
  lg.translate(x, y)
  theme.color(color)
  lg.setLineWidth(2.5)
  lg.setLineJoin("miter")
  if key == "speed" then
    lg.polygon("fill", 3, -10, -6, 2, 0, 2)
    lg.polygon("fill", 0, -2, 6, -2, -3, 10)
  elseif key == "spread" then
    for i = 0, 2 do
      local a = -math.pi / 2 + i * math.pi * 2 / 3
      local ex, ey = math.cos(a) * 8, math.sin(a) * 8
      lg.line(0, 0, ex, ey)
      lg.circle("fill", ex, ey, 2.8)
    end
    lg.circle("fill", 0, 0, 3.4)
  elseif key == "yield" then
    lg.circle("fill", 0, 3, 6)
    lg.polygon("fill", 0, -9, -5.6, 1.4, 5.6, 1.4)
  elseif key == "chain" then
    lg.rotate(-math.pi / 4)
    lg.rectangle("line", -10, -3.5, 11, 7, 3.5, 3.5)
    lg.rectangle("line", -1, -3.5, 11, 7, 3.5, 3.5)
  else
    lg.line(-8, -5, -3, -5, 3, 5, 7, 5)
    lg.line(-8, 5, -3, 5, 3, -5, 7, -5)
    lg.polygon("fill", 9, -5, 5, -8.5, 5, -1.5)
    lg.polygon("fill", 9, 5, 5, 1.5, 5, 8.5)
  end
  lg.setLineJoin("bevel")
  lg.pop()
end

local function drawIdlePanel()
  local g = idleGeometry()
  if not g then return end
  local font = theme.fonts.small
  theme.card(g.x, g.y, g.w, g.h, theme.cream, { shadow = 3, radius = 10, border = 2 })
  drawHoney(g.x + 20, g.y + IDLE_ROW / 2, 9)
  lg.setFont(font)
  theme.color(theme.ink, 0.6)
  lg.print(g.text, g.x + 38, math.floor(g.y + (IDLE_ROW - font:getHeight()) / 2))
end

-- 12345 -> "12.3k", so big counts fit the shop tab.
local function shortNumber(n)
  if n < 10000 then return tostring(n) end
  -- Rounded down, so the tab never shows more nectar than there is.
  local function tenths(v) return (string.format("%.1f", math.floor(v * 10) / 10):gsub("%.0$", "")) end
  if n < 1e6 then return t("number_k", { n = tenths(n / 1000) }) end
  return t("number_m", { n = tenths(n / 1e6) })
end

-- The shop tab: a honeycomb with the nectar count (closed) or a chevron (open). A dot says an
-- upgrade is affordable.
local function drawShopTab(s)
  local b = s.tab
  local mx, my = mousePos()
  local hover = within(mx, my, b.x, b.y, b.w, b.h)
  local off = hover and -2 or 0
  theme.card(b.x + off, b.y, b.w + 14, b.h, s.open and theme.cream or theme.yellow,
    { shadow = 4, radius = 12, border = 2.5 })
  local cx = b.x + off + TAB_W / 2
  if s.open then
    theme.color(theme.ink)
    lg.setLineWidth(4)
    lg.line(cx - 6, b.y + b.h / 2 - 11, cx + 5, b.y + b.h / 2, cx - 6, b.y + b.h / 2 + 11)
  else
    drawHoney(cx, b.y + 22, 13)
    local label = shortNumber(G.garden.nectar)
    lg.setFont(theme.fonts.sticker)
    theme.color(theme.ink)
    lg.print(label, math.floor(cx - theme.fonts.sticker:getWidth(label) / 2), b.y + b.h - 24)
  end
  if s.afford and not s.open then
    local pulse = 1 + 0.15 * math.sin(animationTime() * 6)
    theme.color(theme.ink)
    lg.circle("fill", b.x + off + 6, b.y + 6, 8 * pulse)
    theme.color(theme.pink)
    lg.circle("fill", b.x + off + 6, b.y + 6, 6 * pulse)
  end
end

local function drawShop()
  local s = shopGeometry()
  if not s then return end
  if s.k > 0 then
    theme.color(theme.cream)
    lg.rectangle("fill", s.x, 0, s.w + 20, s.h)
    theme.color(theme.ink)
    lg.rectangle("fill", s.x, 0, 5, s.h)
    theme.shadowText(t("shop_title"), theme.fonts.heading, s.x + 22, 20, theme.yellow, 3)

    -- Nectar counter, idle-game style: the total big, the last minute's earnings below.
    local c = s.counter
    theme.card(c.x, c.y, c.w, c.h, theme.yellow, { shadow = 4, radius = 12 })
    drawHoney(c.x + 26, c.y + c.h / 2, 14)
    local amount = tostring(G.garden.nectar)
    theme.shadowText(fitText(theme.fonts.heading, amount, c.w - 66), theme.fonts.heading, c.x + 48, c.y + 2, theme.white, 2)
    local rate = nectarPerMinute()
    lg.setFont(theme.fonts.small)
    theme.color(theme.ink, 0.85)
    lg.print(fitText(theme.fonts.small, t(rate > 0 and "shop_rate" or "shop_rate_none", { n = rate }), c.w - 62),
      c.x + 49, c.y + c.h - 19)

    local mx, my = mousePos()
    local hovered
    for i, row in ipairs(s.rows) do
      local b = row.button
      local live = b.cost ~= nil
      local hover = s.open and within(mx, my, row.x, row.y, row.w, row.h)
      if hover then hovered = row end
      local off = (hover and live and b.afford) and (love.mouse.isDown(1) and 1 or -1) or 0
      -- The packet: a pale wash of the upgrade's colour, its icon on a solid badge.
      local col = row.color
      local wash = { lerp(col[1], 1, 0.68), lerp(col[2], 1, 0.68), lerp(col[3], 1, 0.68), 1 }
      local rx, ry = row.x + off, row.y + off
      theme.card(rx, ry, row.w, row.h, wash, { shadow = math.max(0, 3 - off), radius = 10, border = 2.5 })
      local bx, by = rx + 26, ry + row.h / 2
      theme.color(col)
      lg.circle("fill", bx, by, 16)
      theme.color(theme.ink)
      lg.setLineWidth(2.5)
      lg.circle("line", bx, by, 16)
      drawUpgradeIcon(row.key, bx, by, theme.onColor(col))
      -- Name and level pips, then the effect now -> next.
      lg.setFont(theme.fonts.button)
      theme.color(theme.ink)
      local name = t("shop_name_" .. row.key)
      local tx = rx + 52
      lg.print(name, tx, ry + 8)
      local px = tx + theme.fonts.button:getWidth(name) + 10
      for p = 1, row.max do
        theme.color(p <= row.level and theme.orange or theme.cream)
        lg.circle("fill", px + (p - 1) * 12, ry + 17, 4)
        theme.color(theme.ink)
        lg.setLineWidth(1.5)
        lg.circle("line", px + (p - 1) * 12, ry + 17, 4)
      end
      local now = upgradeValue(row.key, row.level)
      local effect = live and t("shop_effect", { now = now, next = upgradeValue(row.key, row.level + 1) }) or now
      lg.setFont(theme.fonts.small)
      theme.color(theme.ink, 0.8)
      lg.print(fitText(theme.fonts.small, effect, b.x - tx - 10), tx, ry + row.h - 21)
      -- Price sticker, tilted like a hand-priced packet: yellow when affordable, cream when
      -- not, green MAX once bought out.
      local fill = not live and theme.green or (b.afford and theme.yellow or theme.cream)
      lg.push()
      lg.translate(b.x + off + b.w / 2, b.y + off + b.h / 2)
      lg.rotate(live and (i % 2 == 0 and -0.07 or 0.07) or 0)
      theme.card(-b.w / 2, -b.h / 2, b.w, b.h, fill, { shadow = live and 2 or 0, radius = 6, border = 2 })
      theme.color(theme.onColor(fill))
      lg.setFont(theme.fonts.sticker)
      lg.print(b.label, math.floor(-theme.fonts.sticker:getWidth(b.label) / 2), math.floor(-theme.fonts.sticker:getHeight() / 2))
      lg.pop()
      -- Packets you cannot afford yet fade back.
      if live and not b.afford then
        theme.color(theme.paper, 0.45)
        lg.rectangle("fill", rx - 2, ry - 2, row.w + 4, row.h + 4, 10, 10)
      end
    end
    -- Hovering a row explains the upgrade just below it.
    if hovered then
      local text, font = t("shop_desc_" .. hovered.key), theme.fonts.small
      local w = hovered.w - 24
      local _, lines = font:getWrap(text, w - 20)
      local h = #lines * font:getHeight() + 14
      local x, y = hovered.x + 12, hovered.y + hovered.h - 4
      theme.card(x, y, w, h, theme.ink, { shadow = 0, radius = 8, border = 0 })
      lg.setFont(font)
      theme.color(theme.yellow)
      lg.printf(text, x + 10, y + 7, w - 20)
    end
  end
  drawShopTab(s)
end

-- While a bloom is dragged, dotted lines show which chips its pollen would reach for an untried cross.
local function drawReach(dragItem)
  local dots = {}
  for _, o in ipairs(G.items) do
    if o ~= dragItem and not o.merging and Idle.gap(dragItem, o) <= config.idle.reach
        and not G.garden.recipes[G.brain.key(dragItem.id, o.id)] then
      local dx, dy = o.x - dragItem.x, o.y - dragItem.y
      local n = math.max(1, math.floor(math.sqrt(dx * dx + dy * dy) / 12))
      for i = 1, n - 1 do
        dots[#dots + 1], dots[#dots + 2] = dragItem.x + dx * i / n, dragItem.y + dy * i / n
      end
    end
  end
  if #dots == 0 then return end
  theme.color(theme.orange, 0.7)
  lg.setPointSize(4 * lg.getDPIScale() * theme.scale)
  lg.points(dots)
end

-- Pollen grains arc from one parent to the other while a drift is in flight.
local function drawDrifts()
  if G.settings.reducedMotion then return end
  for _, d in ipairs(G.drifts) do
    local k = d.t / config.idle.drift_time
    local ax, ay, bx, by = d.a.x, d.a.y, d.b.x, d.b.y
    local cx, cy = (ax + bx) / 2, math.min(ay, by) - 50
    for i = 0, 7 do
      local u = k * 1.35 - i * 0.05
      if u > 0 and u < 1 then
        local x = (1 - u) ^ 2 * ax + 2 * (1 - u) * u * cx + u * u * bx
        local y = (1 - u) ^ 2 * ay + 2 * (1 - u) * u * cy + u * u * by + math.sin(d.seed + i * 1.7 + u * 9) * 6
        theme.color(theme.ink)
        lg.circle("fill", x, y, 4.5)
        theme.color(i % 2 == 0 and theme.yellow or theme.orange)
        lg.circle("fill", x, y, 3.2)
      end
    end
  end
end

local function drawItems()
  local dragItem = G.drag and G.drag.item
  local drift = Idle.unlocked(G.garden)
  if drift and dragItem then drawReach(dragItem) end
  for _, it in ipairs(G.items) do
    if it ~= dragItem then
      local s = it.shrink or 1
      local age = G.time - it.born
      if age < POP_TIME and not G.settings.reducedMotion then s = s * easeOutBack(clamp(age / POP_TIME, 0, 1)) end
      local isTarget = G.dropTarget == it and not G.dropBlocked
      if isTarget then s = s * (1.04 + 0.03 * math.sin(animationTime() * 16)) end
      drawChip(it.id, it.x, it.y, {
        w = it.w, scale = s, rot = it.rot,
        fill = isTarget and theme.yellow or theme.white,
        lift = isTarget and 2 or 0,
        dim = not usable(it.id), wilting = wiltsNext(it.id), ripe = drift and it.ripe or nil,
      })
    end
  end
  if drift then drawDrifts() end
  if dragItem then
    local hot = G.dropTarget and not G.dropBlocked
    drawChip(dragItem.id, dragItem.x, dragItem.y, {
      w = dragItem.w, rot = dragItem.rot, lift = 3, scale = 1.06,
      fill = hot and theme.pink or theme.white,
      textColor = hot and theme.white or theme.ink,
      dim = not usable(dragItem.id), wilting = wiltsNext(dragItem.id), ripe = drift and dragItem.ripe or nil,
    })
  end
end

local function drawSidebar()
  local sg = sidebarGeometry()
  theme.color(theme.yellow)
  lg.rectangle("fill", sg.x, 0, sg.w, sg.H)
  theme.color(theme.ink)
  lg.rectangle("fill", sg.x, 0, 5, sg.H)

  theme.shadowText(t("vault_title"), theme.fonts.heading, sg.innerX, 20, theme.white, 3)
  local counter = t("counter", { found = #G.garden.discovered, total = G.brain.count })
  lg.setFont(theme.fonts.body)
  theme.color(theme.ink)
  lg.print(counter, sg.innerX, 56)
  -- Progress toward the next milestone (the whole vocabulary would never visibly move).
  local n = #G.garden.discovered
  local prev, goal = milestoneRange(n)
  local goalText = t("milestone_next", { n = goal })
  lg.setFont(theme.fonts.small)
  local goalW = theme.fonts.small:getWidth(goalText)
  local pbx, pby = sg.innerX + theme.fonts.body:getWidth(counter) + 12, 59
  local pbw = sg.innerX + sg.innerW - pbx - goalW - 8
  if pbw > 30 then
    theme.card(pbx, pby, pbw, 14, theme.white, { shadow = 0, radius = 7, border = 2 })
    local frac = clamp((n - prev) / math.max(1, goal - prev), 0, 1)
    G.barFrac = lerp(G.barFrac or frac, frac, 0.15)
    theme.color(theme.pink)
    lg.rectangle("fill", pbx + 2, pby + 2, math.max(0, (pbw - 4) * G.barFrac), 10, 5, 5)
    theme.color(theme.ink)
    lg.print(goalText, pbx + pbw + 8, pby - 1)
  end

  local s = sg.search
  theme.card(s.x, s.y, s.w, s.h, theme.white, { shadow = 4, radius = 10 })
  Flower.draw(decoStyles[4], s.x + 22, s.y + s.h / 2, 11, animationTime() * 0.6, 1.5)
  lg.setFont(theme.fonts.chip)
  local textY = math.floor(s.y + (s.h - theme.fonts.chip:getHeight()) / 2)
  if G.search == "" then
    theme.color(theme.ink, 0.4)
    lg.print(t("search_placeholder"), s.x + 42, textY)
  else
    local visible = G.search
    while theme.fonts.chip:getWidth(visible) > s.w - 60 do
      visible = visible:sub(utf8.offset(visible, 2) or #visible + 1)
    end
    theme.color(theme.ink)
    lg.print(visible, s.x + 42, textY)
    if (animationTime() * 2) % 2 < 1.2 then
      local cx = s.x + 42 + theme.fonts.chip:getWidth(visible) + 2
      lg.rectangle("fill", cx, textY + 3, 3, theme.fonts.chip:getHeight() - 6)
    end
    if #G.cells > 0 then
      local label = t("search_enter")
      local kw = theme.fonts.sticker:getWidth(label) + 14
      local kx = s.x + s.w - kw - 10
      if kx > s.x + 42 + theme.fonts.chip:getWidth(G.search) + 12 then
        theme.card(kx, s.y + 11, kw, s.h - 22, theme.yellow, { shadow = 2, radius = 5, border = 2 })
        theme.color(theme.ink)
        lg.setFont(theme.fonts.sticker)
        lg.print(label, kx + 7, math.floor(s.y + (s.h - theme.fonts.sticker:getHeight()) / 2))
      end
    end
  end

  local sortW = (sg.innerW - 12) / 2
  for i, def in ipairs({ { "time", t("sort_time") }, { "name", t("sort_name") } }) do
    local x = sg.innerX + (i - 1) * (sortW + 12)
    local active = G.garden.sort == def[1]
    theme.card(x, sg.sortY, sortW, 34, active and theme.ink or theme.cream, { shadow = active and 0 or 3, radius = 8, border = 2.5 })
    theme.color(active and theme.yellow or theme.ink)
    lg.setFont(theme.fonts.button)
    lg.printf(def[2], x, sg.sortY + (34 - theme.fonts.button:getHeight()) / 2, sortW, "center")
  end

  -- Extra headroom above the grid so the first row's NEW stickers are not clipped.
  local us = theme.scale -- scissor rectangles are in window points, not UI units
  lg.setScissor((sg.x + 5) * us, (sg.gridY - 14) * us, (sg.w - 5) * us, (sg.gridH + 20) * us)
  local mx, my = mousePos()
  local hoverCell = (not G.drag) and cellAt(mx, my)
  for _, c in ipairs(G.cells) do
    local y = sg.gridY + c.y - G.scroll
    if y + CHIP_H > sg.gridY - 10 and y < sg.gridY + sg.gridH + 10 then
      local hovered = hoverCell == c
      -- Re-growing a known bloom makes its vault chip blink yellow.
      local flash = G.flash[c.id] and (G.time - G.flash[c.id]) or math.huge
      local blink = flash < 0.9 and (G.settings.reducedMotion or (flash * 6) % 2 < 1.2)
      drawChip(c.id, sg.innerX + c.x + c.w / 2, y + CHIP_H / 2, {
        w = c.w, lift = (hovered or blink) and 2 or 0,
        fill = blink and theme.yellow or (hovered and theme.cream or theme.white),
        isNew = G.newSet[c.id], dim = not usable(c.id), wilting = wiltsNext(c.id),
      })
    end
  end
  lg.setScissor()

  if #G.cells == 0 and G.search ~= "" then
    lg.setFont(theme.fonts.body)
    theme.color(theme.ink)
    lg.printf(t("no_results", { query = G.search }), sg.innerX, sg.gridY + 10, sg.innerW, "left")
  end

  local ms = maxScroll()
  if ms > 0 then
    local trackH = sg.gridH
    local barH = math.max(40, trackH * sg.gridH / G.contentH)
    local barY = sg.gridY + (trackH - barH) * (G.scroll / ms)
    theme.color(theme.ink)
    lg.rectangle("fill", sg.x + sg.w - 12, barY, 6, barH, 3, 3)
  end
end

local function drawHint(cw, H)
  if #G.items > 0 or G.drag then return end
  local text = t("hint_empty")
  lg.setFont(theme.fonts.heading)
  local w = math.min(cw - 120, 620)
  local x = (cw - w) / 2
  local _, lines = theme.fonts.heading:getWrap(text, w - 40)
  local h = #lines * theme.fonts.heading:getHeight() + 40
  local y = H / 2 - h / 2 - 10
  lg.push()
  lg.translate(x + w / 2, y + h / 2)
  lg.rotate(-0.015 + math.sin(animationTime() * 1.3) * 0.006)
  theme.card(-w / 2, -h / 2, w, h, theme.cream, { shadow = 6, radius = 18 })
  theme.color(theme.ink)
  lg.printf(text, -w / 2 + 20, -h / 2 + 20, w - 40, "center")
  lg.pop()
end

-- Control hints as little pills that wrap into the space beside the buttons; pills that do
-- not fit are skipped.
local function drawControls(cw, H)
  local font = theme.fonts.small
  lg.setFont(font)
  local bs = buttons()
  local last = bs[#bs]
  local x0 = last.x + last.w + 22
  local right = cw - 20
  local ph, gap = font:getHeight() + 4, 5
  local x, y = x0, H - 70
  local sep = t("hint_separator")
  local text = t("hint_controls") .. sep
  for part in text:gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do
    local pw = font:getWidth(part) + 14
    if x > x0 and x + pw > right then x, y = x0, y + ph + gap end
    if y + ph > H - 18 then break end
    if x + pw <= right then
      theme.card(x, y, pw, ph, theme.cream, { shadow = 2, radius = ph / 2, border = 1.5 })
      theme.color(theme.ink, 0.75)
      lg.print(part, x + 7, y + 3)
    end
    x = x + pw + gap
  end
end

local function bannerSlide(b)
  if G.settings.reducedMotion then return 1 end
  local inT, outT = 0.35, 0.3
  if b.t < inT then return easeOutBack(b.t / inT) end
  if b.t > BANNER_TIME - outT then return 1 - easeOutCubic((b.t - (BANNER_TIME - outT)) / outT) end
  return 1
end

local function drawCelebration(b, cw, label, labelFill, title, sub)
  local k = bannerSlide(b)
  local w = math.min(cw - 40, math.max(theme.fonts.banner:getWidth(title), theme.fonts.body:getWidth(sub)) + 120)
  local h = 128
  local y = lerp(-h - 20, 140, k)
  lg.push()
  lg.translate(cw / 2, y + h / 2)
  local bt = G.settings.reducedMotion and 0 or b.t
  lg.rotate(0.025 + math.sin(bt * 5) * 0.01)
  theme.card(-w / 2, -h / 2, w, h, theme.yellow, { shadow = 8, radius = 20, border = 4 })
  for i = 0, 1 do
    Flower.draw(decoStyles[3 + i], (i == 0 and -1 or 1) * (w / 2 - 6), -h / 2 + 8, 26, bt * (i == 0 and 2 or -2), 2.5)
  end
  local lw = theme.fonts.sticker:getWidth(label) + 18
  lg.push()
  lg.translate(0, -h / 2 + 2)
  lg.rotate(0.05)
  theme.card(-lw / 2, -12, lw, 26, labelFill, { shadow = 3, radius = 6, border = 2.5 })
  theme.color(theme.white)
  lg.setFont(theme.fonts.sticker)
  lg.print(label, -lw / 2 + 9, -9)
  lg.pop()
  theme.shadowText(title, theme.fonts.banner, -w / 2, -h / 2 + 26, theme.pink, 3, w, "center")
  lg.setFont(theme.fonts.body)
  theme.color(theme.ink, 0.8)
  lg.printf(sub, -w / 2, -h / 2 + 82, w, "center")
  lg.pop()
end

local function drawMilestone(b, cw)
  local complete = b.milestone >= G.brain.count
  local title = complete and t("milestone_complete") or t("milestone_title", { n = b.milestone })
  local sub = complete and t("milestone_complete_sub") or t("milestone_sub")
  drawCelebration(b, cw, t("milestone_label"), theme.violet, title, sub)
end

local function drawQuestBanner(b, cw)
  drawCelebration(b, cw, t("quest_banner_label", { n = b.n }), theme.pink, t("quest_banner_title"),
    t("quest_banner_sub", { name = G.brain:name(b.quest), n = b.crosses, par = b.par }))
end

local function drawBanner(cw)
  local b = G.banners[1]
  if not b then return end
  if b.milestone then return drawMilestone(b, cw) end
  if b.quest then return drawQuestBanner(b, cw) end
  if b.idle then
    return drawCelebration(b, cw, t("idle_banner_label"), theme.orange, t("idle_banner_title"), t("idle_banner_sub"))
  end
  local k = bannerSlide(b)
  local tier = b.tier or 1
  local name = G.brain:name(b.id)
  local from = t(b.drifted and "banner_from_drift" or "banner_from", { a = G.brain:name(b.a), b = G.brain:name(b.b) })
  local nameW = theme.fonts.banner:getWidth(name)
  local w = math.max(nameW, theme.fonts.body:getWidth(from)) + 170
  w = math.min(w, cw - 40)
  local h = 128
  local x = (cw - w) / 2
  local y = lerp(-h - 20, 140, k)
  lg.push()
  lg.translate(x + w / 2, y + h / 2)
  lg.rotate(-0.02)
  theme.card(-w / 2, -h / 2, w, h, theme.white, { shadow = 8, radius = 20, border = 4 })
  local style = Flower.styleFor(G.brain, b.id)
  local bt = G.settings.reducedMotion and 0 or b.t
  Flower.draw(style, -w / 2 + 70, 0, 48 * (0.9 + 0.1 * math.sin(bt * 6)), bt * 1.2, 3)
  local label = t("banner_new_" .. config.rarity[tier].key)
  local lw = theme.fonts.sticker:getWidth(label) + 18
  local fill = tier == 1 and theme.pink or tierColor(tier)
  lg.push()
  lg.translate(-w / 2 + 130 + lw / 2, -h / 2 + 2)
  lg.rotate(-0.06)
  theme.card(-lw / 2, -12, lw, 26, fill, { shadow = 3, radius = 6, border = 2.5 })
  theme.color(theme.onColor(fill))
  lg.setFont(theme.fonts.sticker)
  lg.print(label, -lw / 2 + 9, -9)
  lg.pop()
  theme.shadowText(fitText(theme.fonts.banner, name, w - 150), theme.fonts.banner, -w / 2 + 130, -h / 2 + 26, theme.ink, 0)
  lg.setFont(theme.fonts.body)
  theme.color(theme.ink, 0.7)
  lg.print(fitText(theme.fonts.body, from, w - 152), -w / 2 + 132, -h / 2 + 80)
  lg.pop()
end

local function drawRings()
  if G.settings.reducedMotion then return end
  for _, r in ipairs(G.rings) do
    if r.t > 0 then
      local k = easeOutCubic(clamp(r.t / RING_TIME, 0, 1))
      lg.setLineWidth(7 * (1 - k) + 1)
      theme.color(theme.ink, (1 - k) * 0.9)
      lg.circle("line", r.x + 3, r.y + 3, lerp(12, r.r, k))
      theme.color(r.color, 1 - k)
      lg.circle("line", r.x, r.y, lerp(12, r.r, k))
    end
  end
end

local function drawFloaters()
  lg.setFont(theme.fonts.sticker)
  for _, f in ipairs(G.floaters) do
    local k = f.t / FLOAT_TIME
    local w = theme.fonts.sticker:getWidth(f.text) + 14
    local y = f.y - (G.settings.reducedMotion and 0 or easeOutCubic(k) * 26)
    local a = 1 - k * k
    theme.color(theme.ink, a)
    lg.rectangle("fill", f.x - w / 2, y - 10, w, 20, 10, 10)
    theme.color(theme.yellow, a)
    lg.print(f.text, math.floor(f.x - w / 2 + 7), math.floor(y - 8))
  end
end

local function drawToast(cw, H)
  local text = G.saveError or G.saveNotice or (G.toast and G.toast.text)
  if not text then return end
  lg.setFont(theme.fonts.button)
  local w = math.min(cw - 56, theme.fonts.button:getWidth(text) + 36)
  local _, lines = theme.fonts.button:getWrap(text, w - 36)
  local h = #lines * theme.fonts.button:getHeight() + 24
  local x, y = (cw - w) / 2, H - 130 - h
  theme.card(x, y, w, h, theme.ink, { shadow = 0, radius = 12 })
  theme.color(G.saveError and theme.white or theme.yellow)
  lg.printf(text, x + 18, y + 12, w - 36, "center")
end

local function drawProgress()
  local text = Game.progressText()
  local p = sidebarGeometry().progress
  lg.setFont(theme.fonts.body)
  theme.card(p.x, p.y, p.w, p.h, G.untried <= 1 and theme.pink or theme.cream,
    { shadow = 3, radius = 10, border = 2 })
  theme.color(theme.ink)
  lg.printf(text, p.x + 14, p.y + 10, p.w - 28, "left")
end

local function kinText(id)
  local cached = G.kinCache[id]
  if not cached then
    cached = G.brain:neighbors(id, config.neighbor_count)
    G.kinCache[id] = cached
  end
  local names = {}
  for _, n in ipairs(cached) do
    names[#names + 1] = G.garden.known[n.id] and G.brain:name(n.id) or t("unknown_kin")
  end
  return t("tooltip_neighbors", { list = table.concat(names, t("list_separator")) })
end

-- Generation = longest chain of first discoveries back to the starting seeds (seeds are 0).
local function generation(id)
  local g = G.genCache[id]
  if g then return g end
  local from = G.garden.firstFrom[id]
  if not from then return 0 end
  G.genCache[id] = 0 -- provisional, guards against cycles in hand-edited saves
  g = 1 + math.max(generation(from[1]), generation(from[2]))
  G.genCache[id] = g
  return g
end

-- How many known recipes use `id` as an ingredient (cached until the recipe book changes).
local function usesOf(id)
  local c = G.usesCache
  if c.version ~= G.recipeVersion then
    c = { version = G.recipeVersion, counts = {} }
    for key in pairs(G.garden.recipes) do
      local a, b = key:match("^(%d+):(%d+)$")
      a, b = tonumber(a), tonumber(b)
      c.counts[a] = (c.counts[a] or 0) + 1
      if b ~= a then c.counts[b] = (c.counts[b] or 0) + 1 end
    end
    G.usesCache = c
  end
  return c.counts[id] or 0
end

Game.milestoneRange = function(n) return milestoneRange(n) end

function Game.stats(id)
  return { generation = generation(id), uses = usesOf(id), tier = tierOf(id) }
end

local function drawTooltip(W, H)
  if not G.hoverKey or G.hoverTime < 0.45 or G.drag then return end
  local id = type(G.hoverKey) == "table" and G.hoverKey.id or G.hoverKey
  local from = G.garden.firstFrom[id]
  local line1
  if from then
    line1 = t("tooltip_from", { a = G.brain:name(from[1]), b = G.brain:name(from[2]) })
  else
    line1 = t("tooltip_start")
  end
  local st = Game.stats(id)
  local statLine = t(st.uses == 1 and "tooltip_stats_one" or "tooltip_stats", { gen = st.generation, uses = st.uses })
  if not usable(id) then statLine = statLine .. t("hint_separator") .. t("tooltip_wilted") end
  local line2 = kinText(id)
  local name = G.brain:name(id)
  local rarity = t("rarity_" .. config.rarity[st.tier].key)
  local rw = theme.fonts.sticker:getWidth(rarity) + 14
  local small = theme.fonts.small
  local w = math.max(theme.fonts.heading:getWidth(name) + 70 + rw, small:getWidth(line1),
    small:getWidth(statLine), small:getWidth(line2)) + 28
  w = math.min(w, 440)
  local _, wrap1 = small:getWrap(line1, w - 28)
  local _, wrapStats = small:getWrap(statLine, w - 28)
  local _, wrap2 = small:getWrap(line2, w - 28)
  local h = 60 + (#wrap1 + #wrapStats + #wrap2) * small:getHeight() + 14
  local mx, my = mousePos()
  local x = clamp(mx + 18, 8, W - w - 14)
  local y = clamp(my + 22, 8, H - h - 14)
  if x < mx and y < my then y = math.max(8, my - h - 14) end
  theme.card(x, y, w, h, theme.cream, { shadow = 5, radius = 12 })
  Flower.draw(Flower.styleFor(G.brain, id), x + 30, y + 28, 17, animationTime() * 0.5, 2)
  lg.setFont(theme.fonts.heading)
  theme.color(theme.ink)
  lg.print(fitText(theme.fonts.heading, name, w - rw - 78), x + 54, y + 12)
  local fill = tierColor(st.tier)
  local rx = math.min(x + 54 + theme.fonts.heading:getWidth(name) + 10, x + w - rw - 10)
  theme.card(rx, y + 17, rw, 20, fill, { shadow = 2, radius = 5, border = 2 })
  theme.color(theme.onColor(fill))
  lg.setFont(theme.fonts.sticker)
  lg.print(rarity, rx + 7, y + 19)
  lg.setFont(small)
  theme.color(theme.ink)
  lg.printf(line1, x + 14, y + 52, w - 28)
  theme.color(theme.ink, 0.8)
  local statsY = y + 56 + #wrap1 * small:getHeight()
  lg.printf(statLine, x + 14, statsY, w - 28)
  theme.color(theme.ink, 0.65)
  lg.printf(line2, x + 14, statsY + 4 + #wrapStats * small:getHeight(), w - 28, "left")
end

-- Deterministic screen shake for the garden layer (the vault stays steady).
local function shakeOffset()
  if G.shake <= 0 or G.settings.reducedMotion then return 0, 0 end
  local n = love.math.noise
  return (n(G.time * 37, 1.3) - 0.5) * 2 * G.shake, (n(2.7, G.time * 37) - 0.5) * 2 * G.shake
end

function Game.draw()
  local W, H, cw = layoutMetrics()
  local sx, sy = shakeOffset()
  lg.push()
  lg.scale(theme.scale)
  lg.setLineJoin("bevel")
  lg.push()
  lg.translate(sx, sy)
  drawBackground(W, H, cw)
  drawHeader()
  drawHint(cw, H)
  lg.pop()
  drawQuest()
  drawIdlePanel()
  drawControls(cw, H)
  drawSidebar()
  lg.push()
  lg.translate(sx, sy)
  drawRings()
  drawItems()
  Petals.draw()
  drawFloaters()
  lg.pop()
  drawBanner(cw)
  drawToast(cw, H)
  drawProgress()
  drawShop()
  drawTooltip(W, H)
  drawButtons()
  if G.dialog then Dialog.draw(Game.dialogSpec(), G.dialog.selected) end
  lg.pop()
end

return Game
