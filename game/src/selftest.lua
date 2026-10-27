-- Developer self-test (`love game --selftest`) and screenshot scene (`love game --shot`).
-- Element references come from data (recipes.txt / starting seeds), text from strings/.
local config = require("src.config")
local i18n = require("src.i18n")
local Brain = require("src.brain")
local Game = require("src.game")
local Save = require("src.save")
local Petals = require("src.petals")
local theme = require("src.theme")

local t = i18n.t

local SelfTest = {}

local function info(text) print(t("test_info", { text = text })) end

local function testVocabularyFiltering(brain, check)
  local valid = true
  for _, name in ipairs({ "Feu", "Oui", "Menschen", "Frauen", "Vier", "Bueno", "Dato", "Duro" }) do
    valid = valid and brain:find(name) == nil
  end
  for _, name in ipairs({ "Air", "Chat", "Pain", "Chef", "Menu", "Sushi", "Parfait", "Loin", "Tableau",
    "Llama", "Leer", "Welt", "Gratis", "Gift", "Kind", "Pie", "Wind" }) do
    valid = valid and brain:find(name) ~= nil
  end
  check("test_foreign_filter", valid)
  local fire = brain:find("Fire")
  local result = brain:combine(fire, fire, function(id) return id <= config.start_count end)
  check("test_fire_self", result ~= fire and brain:name(result) ~= "Feu", brain:name(result))
  info(t("test_combo", { a = "Fire", b = "Fire", r = brain:name(result) }))

  local fixture = table.concat({
    "V\t1", "D\tFire", "D\tWater", "D\tSteam", "D\tFeu", "D\tOui", "D\tMenschen", "D\tBueno",
    "R\tFire\tFire\tFeu", "R\tFire\tWater\tSteam", "R\tFeu\tWater\tSteam",
    "R\tWater\tWater\tBueno", "R\tWind\tWind\tMenschen", "R\tMenschen\tFire\tSteam",
    "F\tFeu\tFire\tFire", "F\tSteam\tFire\tWater",
    "C\tFeu\t100\t100", "C\tSteam\t200\t200", "W\tFeu", "W\tFire",
    "C\tMenschen\t100\t100", "C\tBueno\t100\t100", "W\tMenschen", "W\tBueno",
  }, "\n") .. "\n"
  local modes = {
    { false, false, config.save_file, "Feu" }, { true, false, config.hard_save_file, "Menschen" },
    { false, true, config.anti_save_file, "Bueno" }, { true, true, config.anti_hard_save_file, "Vier" },
  }
  for _, mode in ipairs(modes) do
    assert(Save.erase(mode[1], mode[2]))
    assert(require("src.storage").write(mode[3], fixture .. "Q\t" .. mode[4] .. "\t2\t1\t0\n"))
    local saved = assert(Save.read(brain, mode[1], mode[2]))
    local steam, water = brain:find("Steam"), brain:find("Water")
    local recipeCount = 0
    for _ in pairs(saved.recipes) do recipeCount = recipeCount + 1 end
    check("test_filtered_save", #saved.discovered == 3 and recipeCount == 1
      and saved.recipes[Brain.key(fire, water)] == steam
      and saved.firstFrom[steam][1] == fire and #saved.items == 1 and saved.items[1].id == steam
      and #saved.recent == 1 and saved.recent[1] == fire and saved.quest == nil, mode[3])
    assert(Save.erase(mode[1], mode[2]))
  end
end

local function dragFromVault(brain, sourceId, targetItem, mouse)
  local G = Game.state()
  local W, H = love.graphics.getDimensions()
  for y = 0, H, 4 do
    for x = math.floor(W * 0.6), W, 6 do
      mouse[1], mouse[2] = x, y
      Game.mousepressed(x, y, 1)
      if G.drag then
        if G.drag.item.id == sourceId then return x, y end
        Game.mousereleased(x, y, 1)
        G.items = { targetItem }
      end
    end
  end
end

local function testProgress(brain, check)
  local seeds = config.start_count
  local fixture = setmetatable({ count = seeds + 2, overrides = {} }, { __index = brain })
  for a = 1, fixture.count do
    for b = a, fixture.count do fixture.overrides[Brain.key(a, b)] = 1 end
  end

  local function renderStatus(filename)
    local lg = love.graphics
    local canvas = lg.newCanvas(lg.getDimensions())
    lg.push("all")
    lg.setCanvas(canvas)
    Game.draw()
    lg.pop()
    canvas:newImageData():encode("png", filename)
  end

  local function loadWithPairs(n, untried)
    Save.erase()
    Game.init(fixture)
    local G = Game.state()
    G.garden.discovered, G.garden.known = {}, {}
    for id = 1, n do
      G.garden.discovered[id], G.garden.known[id] = id, true
    end
    for a = 1, n do
      for b = a, n do
        local key = Brain.key(a, b)
        if not untried[key] then G.garden.recipes[key] = 1 end
      end
    end
    Game.save()
    return Game.init(fixture)
  end

  local lastKey = Brain.key(1, 2)
  local G = loadWithPairs(seeds, { [lastKey] = true, [Brain.key(2, 2)] = true })
  check("test_pairs_two", G.untried == 2 and Game.progressText() == t("progress_remaining", { n = 2 }))
  Game.combineIds(2, 2)
  check("test_pairs_last", G.untried == 1 and Game.progressText() == t("progress_last"))
  Game.update(3)
  check("test_pairs_last", Game.progressText() == t("progress_last"))
  renderStatus("last-pair.png")
  Game.combineIds(1, 1)
  check("test_pairs_cached", G.untried == 1 and #G.garden.discovered == seeds)
  local rescued = Game.combineIds(2, 1)
  check("test_pairs_rescue", rescued > seeds and G.untried == seeds + 1
    and #G.garden.discovered == seeds + 1)
  Game.combineIds(1, 2)
  check("test_pairs_stable", G.garden.recipes[lastKey] == rescued and G.untried == seeds + 1)
  Game.save()
  G = Game.init(fixture)
  check("test_pairs_reload", G.untried == seeds + 1 and G.garden.recipes[lastKey] == rescued)

  local function queuePair(a, b)
    local ia, ib = Game.spawn(a, 200, 300), Game.spawn(b, 260, 300)
    ia.merging, ib.merging = true, true
    table.insert(G.merges, {
      a = ia, b = ib, t = 0, mx = 230, my = 300,
      ax = ia.x, ay = ia.y, bx = ib.x, by = ib.y,
    })
  end
  G = loadWithPairs(seeds, { [lastKey] = true, [Brain.key(2, 2)] = true })
  queuePair(1, 2)
  queuePair(2, 2)
  Game.update(0.2)
  check("test_pairs_concurrent", #G.garden.discovered == seeds + 1 and G.untried == seeds + 1)
  G = loadWithPairs(seeds, { [lastKey] = true })
  queuePair(1, 2)
  queuePair(2, 1)
  Game.update(0.2)
  check("test_pairs_duplicate", #G.garden.discovered == seeds + 1 and G.untried == seeds + 1)

  G = loadWithPairs(fixture.count - 1, { [lastKey] = true })
  G.garden.recipes[Brain.key(1, fixture.count)] = 1
  Game.save()
  G = Game.init(fixture)
  check("test_pairs_locked", G.untried == 1)
  Game.combineIds(1, 2)
  check("test_pairs_unlocked", G.untried == fixture.count - 1)

  G = loadWithPairs(fixture.count - 1, { [lastKey] = true })
  local final = Game.combineIds(1, 2)
  check("test_pairs_final", final == fixture.count and G.untried == fixture.count
    and Game.progressText() == t("progress_complete", { n = fixture.count }))

  G = loadWithPairs(fixture.count, { [lastKey] = true })
  check("test_pairs_last", G.untried == 1 and Game.progressText() == t("progress_last"))
  Game.combineIds(1, 2)
  check("test_pairs_over", G.untried == 0 and Game.progressText() == t("progress_exhausted"))
  Game.save()
  G = Game.init(fixture)
  Game.combineIds(2, 1)
  check("test_pairs_over_reload", G.untried == 0 and Game.progressText() == t("progress_exhausted"))
  Game.update(0)
  renderStatus("game-over.png")

  -- An older save may already be stuck with undiscovered terms; do not rewrite recipes.
  G = loadWithPairs(seeds, {})
  Game.combineIds(1, 2)
  check("test_pairs_old_save", G.untried == 0 and #G.garden.discovered == seeds
    and G.garden.recipes[lastKey] == 1 and Game.progressText() == t("progress_exhausted"))
  local x = 28
  for _, key in ipairs({ "btn_clear", "btn_tidy",
    require("src.sound").muted and "btn_unmute" or "btn_mute" }) do
    x = x + theme.fonts.button:getWidth(t(key)) + 46
  end
  local y = love.graphics.getHeight() - 45
  Game.mousepressed(x + 10, y, 1)
  Game.keypressed("tab")
  Game.keypressed("return")
  check("test_pairs_reset", G.untried == seeds * (seeds + 1) / 2 and next(G.garden.recipes) == nil)
  Game.save()
  G = Game.init(fixture)
  check("test_pairs_reset_reload", G.untried == seeds * (seeds + 1) / 2)

  fixture.overrides[lastKey] = fixture.count
  local known = function(id) return id < fixture.count end
  local result, overridden = fixture:combine(1, 2, known, true)
  check("test_pairs_new_override", result == fixture.count and overridden)
  fixture.overrides[lastKey] = 1
  local ok, err = pcall(function() fixture:combine(1, 2, function() return true end, true) end)
  check("test_pairs_no_candidate", not ok and tostring(err):find(t("err_no_candidate"), 1, true))
  Save.erase()
end

local function renderTo(filename)
  local lg = love.graphics
  local canvas = lg.newCanvas(lg.getDimensions())
  lg.push("all")
  lg.setCanvas(canvas)
  Game.draw()
  lg.pop()
  if filename then canvas:newImageData():encode("png", filename) end
  return canvas
end

local function testWordProgress(brain, check)
  local modes = { { false, false }, { true, false }, { false, true }, { true, true } }
  for _, mode in ipairs(modes) do assert(Save.erase(mode[1], mode[2])) end
  local G = Game.init(brain, false, false)
  local seedsNew = true
  for id = 1, config.start_count do seedsNew = seedsNew and Game.stats(id).isNew end
  check("test_new_seeds", seedsNew)
  local result = Game.combineIds(1, 2)
  check("test_new_result", Game.stats(result).isNew and not Game.stats(1).isNew
    and not Game.stats(2).isNew)
  G.search, G.layoutDirty = brain:name(result), true
  local planted = Game.plantTopMatch()
  check("test_new_plant", planted and planted.id == result and Game.stats(result).isNew)

  local realGetPosition = love.mouse.getPosition
  local mouse = { 0, 0 }
  love.mouse.getPosition = function() return mouse[1], mouse[2] end
  local ok, err = pcall(function()
    G.items = {}
    G.search, G.layoutDirty = brain:name(result), true
    Game.update(1 / 60)
    local target = Game.spawn(3, 300, 400)
    local sx, sy = dragFromVault(brain, result, target, mouse)
    assert(sx, t("test_drag_grab"))
    assert(Game.stats(result).isNew)
    Game.keypressed("escape")
    assert(not G.drag and Game.stats(result).isNew)
    G.search, G.layoutDirty = brain:name(result), true
    Game.update(1 / 60)
    assert(G.hoverKey == result and Game.stats(result).isNew)
    Game.mousepressed(sx, sy, 1)
    Game.mousereleased(sx, sy, 1)
    assert(Game.stats(result).isNew)
    local item = G.items[#G.items]
    local x, y = item.x * theme.scale, item.y * theme.scale
    local before = #G.items
    Game.mousepressed(x, y, 1)
    Game.mousereleased(x, y, 1)
    Game.mousepressed(x, y, 1)
    Game.mousereleased(x, y, 1)
    assert(#G.items == before + 1 and Game.stats(result).isNew)
    local clone = G.items[#G.items]
    Game.mousepressed(clone.x * theme.scale, clone.y * theme.scale, 2)
    assert(#G.items == before and Game.stats(result).isNew)
    item.merging, target.merging = true, true
    G.merges = { { a = item, b = target, t = 0, mx = 300, my = 400,
      ax = item.x, ay = item.y, bx = target.x, by = target.y } }
    assert(Game.stats(result).isNew)
    Game.update(0.2)
    assert(not Game.stats(result).isNew and not Game.stats(3).isNew)
  end)
  love.mouse.getPosition = realGetPosition
  check("test_new_interactions", ok, err)
  Game.combineIds(1, 2)
  check("test_new_regrown", not Game.stats(result).isNew)
  Game.combineIds(4, 4)
  local selfStats = Game.stats(4)
  check("test_new_self", not selfStats.isNew and selfStats.uses == 1 and selfStats.partners == 0)
  assert(Game.save())
  G = Game.init(brain, false, false)
  check("test_new_reload", not Game.stats(result).isNew and not Game.stats(4).isNew
    and Game.stats(5).isNew)

  assert(Save.erase())
  G = Game.init(brain, false, false)
  for id = config.start_count + 1, 13 do
    G.garden.discovered[#G.garden.discovered + 1], G.garden.known[id] = id, true
  end
  assert(Game.save())
  G = Game.init(brain, false, false)
  Game.combineIds(1, 1)
  for partner = 2, 10 do Game.combineIds(1, partner) end
  local stats = Game.stats(1)
  check("test_golden_nine", stats.partners == 9 and stats.uses == 10 and not stats.golden)
  for _ = 1, 12 do Game.combineIds(10, 1) end
  Game.combineIds(1, 1)
  stats = Game.stats(1)
  check("test_golden_repeats", stats.partners == 9 and stats.uses == 10 and not stats.golden
    and Game.stats(10).partners == 1)

  local function renderProgress(filename)
    G.items, G.banners, G.floaters, G.flash, G.rings, G.shake, Petals.list = {}, {}, {}, {}, {}, 0, {}
    G.search, G.layoutDirty = brain:name(1), true
    Game.spawn(1, 250, 400).born = -10
    Game.spawn(13, 480, 400).born = -10
    Game.update(1 / 60)
    local realCard, realPrint = theme.card, love.graphics.print
    local gold, new, wilting = 0, 0, 0
    theme.card = function(x, y, w, h, fill, opts)
      if fill == theme.gold and opts and opts.borderColor == nil then gold = gold + 1 end
      return realCard(x, y, w, h, fill, opts)
    end
    love.graphics.print = function(text, ...)
      if text == t("sticker_new") then new = new + 1 end
      if text == t("sticker_new_wilting") then wilting = wilting + 1 end
      return realPrint(text, ...)
    end
    local rendered, canvas = pcall(renderTo, filename)
    theme.card, love.graphics.print = realCard, realPrint
    assert(rendered, canvas)
    return gold, new, wilting, canvas
  end
  local gold = renderProgress()
  check("test_golden_render_nine", gold == 0)
  Game.combineIds(11, 1)
  stats = Game.stats(1)
  check("test_golden_ten", stats.partners == 10 and stats.golden and not stats.isNew
    and Game.stats(11).partners == 1)
  local new
  gold, new = renderProgress("word-progress.png")
  check("test_golden_render", gold == 2 and new >= 1, gold .. "/" .. new)
  G.settings.reducedMotion = true
  gold, new = renderProgress("word-progress-reduced.png")
  check("test_golden_render", gold == 2 and new >= 1, gold .. "/" .. new)
  local function goldenPixels()
    local image = renderTo():newImageData()
    local scale = theme.scale * love.graphics.getDPIScale()
    local item = G.items[1]
    local crop = love.image.newImageData(math.floor(item.w * scale), math.floor(item.h * scale))
    crop:paste(image, 0, 0, math.floor((item.x - item.w / 2) * scale),
      math.floor((item.y - item.h / 2) * scale), crop:getDimensions())
    return crop:getString()
  end
  local still = goldenPixels()
  G.time = G.time + 1
  check("test_golden_motion", goldenPixels() == still)
  G.settings.reducedMotion = false
  Game.combineIds(1, 12)
  check("test_golden_more", Game.stats(1).partners == 11 and Game.stats(1).golden)
  assert(Game.save())
  G = Game.init(brain, false, false)
  check("test_golden_reload", Game.stats(1).partners == 11 and Game.stats(1).golden
    and Game.stats(13).isNew)

  local saved = assert(Save.read(brain))
  for i = 2, #modes do
    local hard, anti = modes[i][1], modes[i][2]
    G = Game.init(brain, hard, anti)
    check("test_word_modes", Game.stats(1).isNew and Game.stats(1).partners == 0
      and not Game.stats(1).golden)
    saved.hard, saved.anti, saved.recent = hard, anti, { 13 }
    for id = 2, 12 do saved.recent[#saved.recent + 1] = id end
    assert(Save.write(saved, brain))
    G = Game.init(brain, hard, anti)
    check("test_golden_reload", Game.stats(1).partners == 11 and Game.stats(1).golden
      and Game.stats(13).isNew)
    if hard then
      local wilting
      gold, new, wilting = renderProgress()
      check("test_new_wilting", gold == 2 and wilting >= 1 and not Game.usable(1))
    end
  end

  G = Game.init(brain, false, false)
  for _, button in ipairs(Game.buttons()) do
    if button.key == "reset" then
      Game.mousepressed((button.x + 5) * theme.scale, (button.y + 5) * theme.scale, 1)
      break
    end
  end
  Game.keypressed("tab")
  Game.keypressed("return")
  stats = Game.stats(1)
  check("test_word_reset", stats.isNew and stats.partners == 0 and not stats.golden)
  G = Game.init(brain, false, false)
  stats = Game.stats(1)
  check("test_word_reset", stats.isNew and stats.partners == 0 and not stats.golden)
  for _, mode in ipairs(modes) do assert(Save.erase(mode[1], mode[2])) end
end

local function testQuest(brain, check)
  local Quest = require("src.quest")
  local strings = require("strings." .. config.language)
  local warmthBad = {}
  for _, def in ipairs(config.quest.warmth) do
    if strings["warmth_" .. def.key] == nil then warmthBad[#warmthBad + 1] = def.key end
  end
  local lo, loLevel = Quest.warmth(-1)
  local hi, hiLevel = Quest.warmth(1)
  check("test_quest_strings", #warmthBad == 0 and lo == 0 and loLevel == 1 and hi == 1
    and hiLevel == #config.quest.warmth, table.concat(warmthBad, ", "))

  Save.erase()
  Game.init(brain)
  local G = Game.state()
  local noQuestAtInit = G.garden.quest == nil
  Game.update(1 / 60)
  local q = G.garden.quest
  check("test_quest_roll", noQuestAtInit and q and not G.garden.known[q.target] and not q.done
    and q.crosses == 0 and q.par >= 1 and q.par == #G.questChain, q and brain:name(q.target))
  info(t("test_quest_info", { name = brain:name(q.target), par = q.par }))

  local t0 = love.timer.getTime()
  for _ = 1, 5 do Game.rollQuest() end
  local ms = (love.timer.getTime() - t0) * 200
  check("test_quest_speed", ms < 250, string.format("%.1f", ms))
  info(t("test_quest_speed_info", { ms = string.format("%.1f", ms) }))
  q = G.garden.quest

  G.items = {}
  local card, clear = Game.questCard(), true
  for _ = 1, 12 do
    G.search = brain.lower[1]
    G.layoutDirty = true
    local it = Game.plantTopMatch()
    if it.x + it.w / 2 > card.x and it.x - it.w / 2 < card.x + card.w
        and it.y + it.h / 2 > card.y and it.y - it.h / 2 < card.y + card.h then
      clear = false
    end
  end
  local tidyX = 28 + theme.fonts.button:getWidth(t("btn_clear")) + 46 + 10
  Game.mousepressed(tidyX, love.graphics.getHeight() - 45, 1)
  for _ = 1, 120 do Game.update(1 / 60) end
  for _, it in ipairs(G.items) do
    if it.y - it.h / 2 < card.y + card.h and it.x + it.w / 2 > card.x then clear = false end
  end
  check("test_quest_clear", clear and #G.items == 12, #G.items)
  G.items = {}

  local bestS = -math.huge
  for _, id in ipairs(G.garden.discovered) do bestS = math.max(bestS, brain:similarity(id, q.target)) end
  check("test_quest_warmth", G.questBest and math.abs(G.questBest.s - bestS) < 1e-9, G.questBest and G.questBest.s)

  -- Replay the quest's own chain through the garden: it must grow exactly the promised blooms.
  local chain = G.questChain
  G.questBest = { id = 1, s = -2 }
  local replayOk, crossesOk = true, true
  for i, step in ipairs(chain) do
    local got = Game.combineIds(step[1], step[2])
    if got ~= step[3] then replayOk = false end
    if i == 1 then
      if #chain > 1 then
        local warmer = #G.floaters == 1 and G.floaters[1].text == t("float_warmer") and G.questBest.id == got
        check("test_quest_warmer", warmer, #G.floaters)
      end
      Game.combineIds(step[1], step[2])
      crossesOk = q.crosses == 1
    end
    G.items = {}
  end
  check("test_quest_reach", replayOk and G.garden.known[q.target], brain:name(q.target))
  check("test_quest_crosses", crossesOk and q.crosses == q.par, q.crosses .. "/" .. q.par)
  local banner
  for _, b in ipairs(G.banners) do if b.quest then banner = b end end
  check("test_quest_complete", q.done and G.garden.questsDone == 1 and banner and banner.quest == q.target
    and banner.n == 1 and Quest.warmth(G.questBest.s) == 1, G.garden.questsDone)
  while G.banners[1] ~= banner do table.remove(G.banners, 1) end
  Game.update(1 / 60)
  renderTo("quest-banner.png")
  G.banners = {}
  renderTo("quest-done.png")

  local doneTarget = q.target
  Game.save()
  Game.init(brain)
  G = Game.state()
  local sq = G.garden.quest
  check("test_quest_save", sq and sq.target == doneTarget and sq.done and sq.crosses == q.crosses
    and sq.par == q.par and G.garden.questsDone == 1, sq and brain:name(sq.target))

  local b = Game.questCard().button
  Game.mousepressed(b.x + 4, b.y + 4, 1)
  local nq = G.garden.quest
  check("test_quest_next", nq and not nq.done and nq.target ~= doneTarget and nq.crosses == 0
    and G.garden.questsDone == 1, nq and brain:name(nq.target))
  renderTo("quest.png")
  Game.save()
  Game.init(brain)
  G = Game.state()
  check("test_quest_save", G.garden.quest.target == nq.target and not G.garden.quest.done
    and G.questBest ~= nil, brain:name(G.garden.quest.target))

  b = Game.questCard().button
  local cx, cy = b.x + b.w / 2, b.y + b.h / 2
  local cover = Game.spawn(1, cx, cy)
  local covered = G.garden.quest.target
  Game.mousepressed(cx, cy, 1)
  check("test_quest_cover", G.drag and G.drag.item == cover and G.garden.quest.target == covered)
  Game.mousereleased(cx, cy, 1)
  G.items = {}

  b = Game.questCard().button
  local skipped = G.garden.quest.target
  Game.mousepressed(b.x + 4, b.y + 4, 1)
  check("test_quest_skip", G.garden.quest.target ~= skipped and not G.garden.quest.done
    and G.garden.questsDone == 1, brain:name(G.garden.quest.target))

  local x = 28
  for _, key in ipairs({ "btn_clear", "btn_tidy",
    require("src.sound").muted and "btn_unmute" or "btn_mute" }) do
    x = x + theme.fonts.button:getWidth(t(key)) + 46
  end
  local y = love.graphics.getHeight() - 45
  Game.mousepressed(x + 10, y, 1)
  Game.keypressed("tab")
  Game.keypressed("return")
  local cleared = G.garden.quest == nil and G.garden.questsDone == 0
  Game.update(1 / 60)
  check("test_quest_reset", cleared and G.garden.quest and not G.garden.known[G.garden.quest.target])

  -- A garden whose every cross is already known has no reachable quest.
  local fixture = setmetatable({ count = config.start_count + 1, overrides = {} }, { __index = brain })
  for i = 1, fixture.count do
    for j = i, fixture.count do fixture.overrides[Brain.key(i, j)] = 1 end
  end
  Save.erase()
  Game.init(fixture)
  G = Game.state()
  Game.update(1 / 60)
  check("test_quest_none", G.garden.quest == nil and G.questBlocked ~= nil)
  renderTo("quest-none.png")
  G.garden.quest = { target = fixture.count, par = 1, crosses = 0, done = false }
  b = Game.questCard().button
  Game.mousepressed(b.x + 4, b.y + 4, 1)
  check("test_quest_keep", G.garden.quest and G.garden.quest.target == fixture.count
    and G.toast and G.toast.text == t("toast_no_quest"))
  Save.erase()
end

local function testHard(brain, check)
  local Quest = require("src.quest")
  local window = config.hard.window
  Save.erase(true)
  Save.erase()
  Save.writeMode(false)
  Game.init(brain, true)
  local G = Game.state()
  local seeds = config.start_count
  check("test_hard_fresh", G.garden.hard and #G.garden.recent == seeds
    and G.untried == seeds * (seeds + 1) / 2 and Game.usable(1), #G.garden.recent)

  local function windowPairs()
    local n = 0
    local list = G.garden.recent
    for i = 1, #list do
      for j = i, #list do
        if not G.garden.recipes[Brain.key(list[i], list[j])] then n = n + 1 end
      end
    end
    return n
  end

  -- Random play within the window; every result becomes the newest usable bloom.
  love.math.setRandomSeed(11)
  local slideOk, stuck, crosses = true, 0, 400
  for _ = 1, crosses do
    local list = G.garden.recent
    local r = Game.combineIds(list[love.math.random(#list)], list[love.math.random(#list)])
    G.items = {}
    if G.garden.recent[#G.garden.recent] ~= r or #G.garden.recent > window
        or G.untried ~= windowPairs() then
      slideOk = false
    end
    if G.untried == 0 then stuck = stuck + 1 end
  end
  local wilted
  for _, id in ipairs(G.garden.discovered) do
    if not Game.usable(id) then wilted = id break end
  end
  check("test_hard_window", slideOk and #G.garden.recent == window and wilted ~= nil, #G.garden.recent)
  info(t("test_hard_info", { n = crosses, found = #G.garden.discovered, stuck = stuck }))

  -- Re-growing a wilted bloom from a known recipe revives it as the newest.
  local revA, revB, revR
  for key, r in pairs(G.garden.recipes) do
    if not Game.usable(r) then
      local a, b = key:match("^(%d+):(%d+)$")
      revA, revB, revR = tonumber(a), tonumber(b), r
      break
    end
  end
  local oldest = G.garden.recent[1]
  Game.combineIds(revA, revB)
  G.items = {}
  check("test_hard_revive", revR and Game.usable(revR) and G.garden.recent[#G.garden.recent] == revR
    and not Game.usable(oldest) and G.untried == windowPairs(), revR and brain:name(revR))

  -- Usable blooms come first in the vault; a wilted top match is not planted.
  G.search, G.layoutDirty = "", true
  Game.update(1 / 60)
  local seenWilted, orderOk = false, true
  for _, c in ipairs(G.cells) do
    if not Game.usable(c.id) then seenWilted = true elseif seenWilted then orderOk = false end
  end
  check("test_hard_vault", orderOk and seenWilted and G.cells[1].id == revR
    and G.cells[window].id == G.garden.recent[1])
  wilted = nil
  for _, id in ipairs(G.garden.discovered) do
    if not Game.usable(id) then
      local clash = false
      for _, u in ipairs(G.garden.recent) do
        if brain.lower[u]:find(brain.lower[id], 1, true) then clash = true end
      end
      if not clash then wilted = id break end
    end
  end
  G.search, G.layoutDirty, G.toast = brain.lower[wilted], true, nil
  local planted = Game.plantTopMatch()
  check("test_hard_plant", planted == nil and #G.items == 0 and G.toast
    and G.toast.text == t("toast_wilted", { n = window }), brain:name(wilted))
  G.search, G.layoutDirty = "", true

  -- Dropping a usable bloom onto a wilted one is refused.
  local realGetPosition = love.mouse.getPosition
  local mouse = { 0, 0 }
  love.mouse.getPosition = function() return mouse[1], mouse[2] end
  local recipesBefore = 0
  for _ in pairs(G.garden.recipes) do recipesBefore = recipesBefore + 1 end
  local ok, err = pcall(function()
    local dead = Game.spawn(wilted, 300, 420)
    local live = Game.spawn(G.garden.recent[#G.garden.recent], 520, 420)
    dead.born, live.born = -10, -10
    mouse[1], mouse[2] = live.x, live.y
    Game.mousepressed(live.x, live.y, 1)
    assert(G.drag and G.drag.item == live, t("test_drag_grab"))
    for step = 1, 10 do
      mouse[1] = 520 + (300 - 520) * step / 10
      Game.update(1 / 60)
    end
    assert(G.dropTarget == dead and G.dropBlocked, t("test_drag_target"))
    Game.mousereleased(mouse[1], mouse[2], 1)
    for _ = 1, 30 do Game.update(1 / 60) end
    assert(#G.items == 2 and #G.merges == 0, t("test_drag_count", { n = #G.items }))
  end)
  love.mouse.getPosition = realGetPosition
  local recipesAfter = 0
  for _ in pairs(G.garden.recipes) do recipesAfter = recipesAfter + 1 end
  check("test_hard_refuse", ok and recipesAfter == recipesBefore and G.toast
    and G.toast.text == t("toast_wilted", { n = window }), err)
  G.banners, G.floaters, G.flash = {}, {}, {}
  for i = #Petals.list, 1, -1 do
    if not Petals.list[i].ambient then table.remove(Petals.list, i) end
  end
  for i = 0, 3 do Game.spawn(G.garden.recent[#G.garden.recent - i], 160 + i * 170, 640) end
  Game.update(1)
  renderTo("hard.png")
  G.items = {}

  -- A chain that needs a wilted bloom is not a valid hard-mode quest.
  local live = G.garden.recent[#G.garden.recent]
  local probe = brain:combine(wilted, live, function(w) return G.garden.known[w] end)
  check("test_hard_quest_verify", not Quest.verify(brain, G.garden, { { wilted, live, probe } })
    and Quest.verify(brain, { known = G.garden.known, recipes = G.garden.recipes, discovered = G.garden.discovered },
      { { wilted, live, G.garden.recipes[Brain.key(wilted, live)] or probe } }))

  -- Hard-mode quests are reachable by crossing only usable blooms.
  G.garden.quest, G.questBlocked = nil, nil
  local t0 = love.timer.getTime()
  local rolled = Game.rollQuest()
  local ms = (love.timer.getTime() - t0) * 1000
  local q = G.garden.quest
  local replayOk = rolled and q ~= nil
  for _, step in ipairs(rolled and G.questChain or {}) do
    if not (Game.usable(step[1]) and Game.usable(step[2])) then replayOk = false end
    if Game.combineIds(step[1], step[2]) ~= step[3] then replayOk = false end
    G.items = {}
  end
  check("test_hard_quest", replayOk and q.done and ms < 250, q and brain:name(q.target))

  -- The last untried pair in the window still rescues with a new bloom.
  local fixture = setmetatable({ count = seeds + 2, overrides = {} }, { __index = brain })
  for a = 1, fixture.count do
    for b = a, fixture.count do fixture.overrides[Brain.key(a, b)] = 1 end
  end
  Save.erase(true)
  Game.init(fixture, true)
  G = Game.state()
  for a = 1, seeds do
    for b = a, seeds do
      if not (a == 1 and b == 2) then G.garden.recipes[Brain.key(a, b)] = 1 end
    end
  end
  Game.save()
  G = Game.init(fixture, true)
  local lastOk = G.untried == 1 and Game.progressText() == t("progress_hard_last")
  local rescued = Game.combineIds(1, 2)
  check("test_hard_rescue", lastOk and rescued > seeds and G.garden.recent[#G.garden.recent] == rescued
    and G.untried == seeds + 1, G.untried)
  G.garden.recipes[Brain.key(rescued, rescued)] = 1
  for i = 1, seeds do G.garden.recipes[Brain.key(i, rescued)] = 1 end
  Game.combineIds(1, 1)
  check("test_hard_stuck", G.untried == 0 and Game.progressText() == t("progress_hard_stuck"), G.untried)
  Save.erase(true)

  -- Each mode keeps its own garden; the mode button switches and is remembered.
  Game.init(brain, false)
  G = Game.state()
  local o = brain.overrideList[1]
  Game.combineIds(o[1], o[2])
  local normalCount = #G.garden.discovered
  local x = 28
  for _, key in ipairs({ "btn_clear", "btn_tidy",
    require("src.sound").muted and "btn_unmute" or "btn_mute", "btn_reset" }) do
    x = x + theme.fonts.button:getWidth(t(key)) + 46
  end
  Game.mousepressed(x + 10, love.graphics.getHeight() - 45, 1)
  G = Game.state()
  local hardOn = G.garden.hard and #G.garden.discovered == seeds and Save.readMode().hard
  Game.combineIds(1, 1)
  Game.combineIds(2, 3)
  local hardCount, hardRecent = #G.garden.discovered, table.concat(G.garden.recent, ",")
  Game.save()
  G = Game.init(brain)
  local hardKept = G.garden.hard and #G.garden.discovered == hardCount
    and table.concat(G.garden.recent, ",") == hardRecent
  Game.setHard(false)
  G = Game.state()
  check("test_hard_modes", hardOn and hardKept and not G.garden.hard and #G.garden.discovered == normalCount
    and not Save.readMode().hard, tostring(hardOn) .. "/" .. tostring(hardKept))
  Save.erase(true)
  Save.erase()
  Save.writeMode(false)
end

function SelfTest.run(brain)
  assert(require("src.storage").erase("settings.sav"))
  assert(Save.writeMode(false))
  local passed, failed = 0, 0
  local function check(key, ok, detail)
    if ok then
      passed = passed + 1
      print(t("test_pass", { name = t(key) }))
    else
      failed = failed + 1
      print(t("test_fail", { name = t(key), detail = tostring(detail) }))
    end
  end

  check("test_vocab", brain.count > 1000 and #brain.names == brain.count, brain.count)
  check("test_recipes", #brain.warnings == 0 and #brain.overrideList >= 2, table.concat(brain.warnings, "; "))
  testVocabularyFiltering(brain, check)

  local strings = require("strings." .. config.language)
  local missing = {}
  local files = { "main.lua", "conf.lua" }
  for _, f in ipairs(love.filesystem.getDirectoryItems("src")) do files[#files + 1] = "src/" .. f end
  for _, file in ipairs(files) do
    local src = love.filesystem.read(file)
    for key, after in src:gmatch("[^%w_]t%(%s*\"([%w_]+)\"%s*(.?.?)") do
      -- t("prefix_" .. tier) builds keys dynamically; test_rarity_strings covers those.
      if after ~= ".." and strings[key] == nil then missing[#missing + 1] = file .. ":" .. key end
    end
    for key in src:gmatch("check%(%s*\"([%w_]+)\"") do
      if strings[key] == nil then missing[#missing + 1] = file .. ":" .. key end
    end
  end
  check("test_strings", #missing == 0, table.concat(missing, ", "))

  local o1, o2 = brain.overrideList[1], brain.overrideList[2]
  check("test_override", brain:combine(o1[1], o1[2]) == o1[3], brain:name(brain:combine(o1[1], o1[2])))

  for a = 1, config.start_count do
    for b = a + 1, config.start_count do
      local r1, r2 = brain:combine(a, b), brain:combine(b, a)
      if r1 ~= r2 or r1 == a or r1 == b then
        check(r1 ~= r2 and "test_symmetric" or "test_excludes", false, brain:name(a) .. "/" .. brain:name(b))
      end
    end
  end
  local seeds = config.start_count
  local s1, s2 = brain:combine(seeds, seeds - 1), brain:combine(seeds - 1, seeds)
  check("test_symmetric", s1 == s2, tostring(s1) .. "/" .. tostring(s2))
  check("test_excludes", s1 ~= seeds and s1 ~= seeds - 1, brain:name(s1))
  for i = 1, math.min(5, #brain.overrideList - 1) do
    local a, b = brain.overrideList[i][3], brain.overrideList[i + 1][3]
    local r = brain:combine(a, b)
    info(t("test_combo", { a = brain:name(a), b = brain:name(b), r = brain:name(r) }))
  end

  local t0 = love.timer.getTime()
  for i = 1, 100 do brain:combine(i, i + 7) end
  local ms = (love.timer.getTime() - t0) * 10
  check("test_speed", ms < 50, string.format("%.2f", ms))
  info(t("test_speed_info", { ms = string.format("%.2f", ms) }))

  -- Pruned search must pick exactly what scoring every word would pick.
  local function bruteCombine(a, b, isKnown)
    local dim, vec, hub, family = brain.dim, brain.vec, brain.hub, brain.family
    local mix, norm = {}, 0
    for k = 1, dim do
      mix[k] = vec[(a - 1) * dim + k] + vec[(b - 1) * dim + k]
      norm = norm + mix[k] * mix[k]
    end
    norm = math.sqrt(norm)
    local best, bestS = nil, -math.huge
    for w = 1, brain.count do
      if w ~= a and w ~= b then
        local s = 0
        for k = 1, dim do s = s + vec[(w - 1) * dim + k] * mix[k] end
        s = s / norm - config.hub_penalty * hub[w]
        if isKnown and not isKnown(w) and not isKnown(family[w]) then s = s + config.novelty_bonus end
        if brain:isVariant(w, a) or brain:isVariant(w, b) then s = s - config.variant_penalty end
        if s > bestS then best, bestS = w, s end
      end
    end
    return best
  end
  local exactMisses = {}
  local knownSet = {}
  for i = 1, 400 do knownSet[(i * 53) % brain.count + 1] = true end
  local isKnownT = function(w) return knownSet[w] end
  for i = 1, 16 do
    local a, b = (i * 7919) % brain.count + 1, (i * 104729) % brain.count + 1
    if not brain.overrides[Brain.key(a, b)] then
      local fast = brain:combine(a, b, i % 2 == 0 and isKnownT or nil)
      local slow = bruteCombine(a, b, i % 2 == 0 and isKnownT or nil)
      if fast ~= slow then exactMisses[#exactMisses + 1] = brain:name(a) .. "+" .. brain:name(b) end
    end
  end
  check("test_prune_exact", #exactMisses == 0, table.concat(exactMisses, ", "))

  local id = brain:find("Volcano") or brain:find("Fire") or 1
  local kin = brain:neighbors(id, config.neighbor_count)
  local bestKin, bestKinS = {}, {}
  for w = 1, brain.count do
    if w ~= id and brain.family[w] ~= brain.family[id] and not brain:isVariant(w, id) then
      local s = brain:similarity(id, w)
      for j = 1, config.neighbor_count do
        if not bestKinS[j] or s > bestKinS[j] then
          table.insert(bestKin, j, w)
          table.insert(bestKinS, j, s)
          bestKin[config.neighbor_count + 1], bestKinS[config.neighbor_count + 1] = nil, nil
          break
        end
      end
    end
  end
  local kinOk = #kin == config.neighbor_count
  for j = 1, #kin do kinOk = kinOk and kin[j].id == bestKin[j] end
  check("test_neighbors_exact", kinOk, brain:name(id))
  t0 = love.timer.getTime()
  for i = 1, 20 do brain:neighbors(i * 31, config.neighbor_count) end
  local kinMs = (love.timer.getTime() - t0) * 50
  check("test_neighbors_speed", kinMs < 50, string.format("%.2f", kinMs))

  -- Trivial variants are penalised, compounds and short look-alikes are not.
  local function variant(x, y)
    local ix, iy = brain:find(x), brain:find(y)
    return ix and iy and brain:isVariant(ix, iy)
  end
  local variantCases = {
    { "Waves", "Wave", true }, { "Planting", "Plant", true }, { "Connecting", "Connection", true },
    { "Waterfall", "Water", false }, { "Window", "Wind", false }, { "Seed", "See", false },
  }
  local variantBad = {}
  for _, c in ipairs(variantCases) do
    if brain:find(c[1]) and brain:find(c[2]) and (variant(c[1], c[2]) and true or false) ~= c[3] then
      variantBad[#variantBad + 1] = c[1] .. "/" .. c[2]
    end
  end
  check("test_variants", #variantBad == 0, table.concat(variantBad, ", "))
  local inflected = 0
  for i = 1, 60 do
    local a, b = (i * 7919) % 4000 + 1, (i * 15485863) % 4000 + 1
    local r = brain:combine(a, b)
    if brain.family[r] == brain.family[a] or brain.family[r] == brain.family[b] then inflected = inflected + 1 end
  end
  check("test_no_inflections", inflected <= 6, inflected)

  local tierBad = {}
  for _, def in ipairs(config.rarity) do
    for _, prefix in ipairs({ "rarity_", "banner_new_" }) do
      if strings[prefix .. def.key] == nil then tierBad[#tierBad + 1] = prefix .. def.key end
    end
  end
  check("test_rarity_strings", #tierBad == 0, table.concat(tierBad, ", "))
  local tiersSeen = {}
  for w = 1, brain.count do tiersSeen[brain:rarity(w)] = true end
  check("test_rarity_tiers", #tiersSeen == #config.rarity, #tiersSeen)

  Save.erase()
  Game.init(brain)
  local G = Game.state()
  check("test_fresh", #G.garden.discovered == config.start_count, #G.garden.discovered)
  check("test_pairs_initial", G.untried == config.start_count * (config.start_count + 1) / 2)
  local r1 = Game.combineIds(o1[1], o1[2])
  check("test_discovers", G.garden.known[r1] and #G.garden.discovered == config.start_count + 1)
  local r2 = Game.combineIds(o2[1], o2[2])
  Game.spawn(r2, 300, 300)
  Game.save()
  Game.init(brain)
  G = Game.state()
  check("test_save_disc", G.garden.known[r1] and G.garden.known[r2], #G.garden.discovered)
  check("test_save_recipes", G.garden.recipes[Brain.key(o1[1], o1[2])] == r1)
  check("test_save_items", #G.items >= 1, #G.items)
  Save.erase()

  -- Simulated mouse: drag the first override's ingredient from the vault onto the second.
  Game.init(brain)
  G = Game.state()
  local realGetPosition = love.mouse.getPosition
  local mouse = { 0, 0 }
  love.mouse.getPosition = function() return mouse[1], mouse[2] end
  local ok, err = pcall(function()
    Game.update(1 / 60)
    local target = Game.spawn(o1[2], 300, 400)
    target.born = -10
    local sx, sy = dragFromVault(brain, o1[1], target, mouse)
    assert(sx, t("test_drag_grab"))
    for step = 1, 10 do
      mouse[1] = sx + (300 - sx) * step / 10
      mouse[2] = sy + (400 - sy) * step / 10
      Game.update(1 / 60)
    end
    assert(G.dropTarget == target, t("test_drag_target"))
    Game.mousereleased(mouse[1], mouse[2], 1)
    for _ = 1, 30 do Game.update(1 / 60) end
    assert(#G.items == 1, t("test_drag_count", { n = #G.items }))
    local got = G.items[1].id
    assert(got == o1[3], t("test_drag_result", { want = brain:name(o1[3]), got = brain:name(got) }))
    assert(G.garden.known[got], t("test_drag_result", { want = brain:name(o1[3]), got = brain:name(got) }))
    local it = G.items[1]
    mouse[1], mouse[2] = it.x, it.y
    Game.mousepressed(it.x, it.y, 1)
    mouse[1] = love.graphics.getWidth() - 40
    Game.update(1 / 60)
    Game.mousereleased(mouse[1], mouse[2], 1)
    assert(#G.items == 0, t("test_drag_discard"))
  end)
  love.mouse.getPosition = realGetPosition
  check("test_drag", ok, err)
  Save.erase()

  testProgress(brain, check)
  testWordProgress(brain, check)
  testQuest(brain, check)
  testHard(brain, check)
  require("src.anti_test").run(brain, check)

  -- Milestones, rarity feedback, known-result feedback, stats and keyboard planting.
  Game.init(brain)
  G = Game.state()
  local steam = o1[3]
  local filler = {}
  for w = config.start_count + 1, brain.count do
    if #filler == 9 - config.start_count then break end
    if w ~= steam and not brain.overrides[Brain.key(w, w)] then filler[#filler + 1] = w end
  end
  for _, w in ipairs(filler) do
    G.garden.known[w] = true
    table.insert(G.garden.discovered, w)
  end
  local prev, goal = Game.milestoneRange(#G.garden.discovered)
  check("test_milestone_range", prev == 0 and goal == 10, prev .. "/" .. goal)
  Game.combineIds(o1[1], o1[2])
  local gotMilestone = false
  for _, b in ipairs(G.banners) do gotMilestone = gotMilestone or b.milestone == 10 end
  check("test_milestone", #G.garden.discovered == 10 and gotMilestone, #G.garden.discovered)
  prev, goal = Game.milestoneRange(10)
  check("test_milestone_range", prev == 10 and goal == 25, prev .. "/" .. goal)
  Game.update(1)
  Game.combineIds(o1[1], o1[2])
  check("test_known_feedback", #G.floaters == 1 and G.flash[steam] ~= nil, #G.floaters)
  local st = Game.stats(steam)
  local seedStats = Game.stats(o1[1])
  check("test_stats", st.generation == 1 and seedStats.generation == 0 and seedStats.uses >= 1,
    st.generation .. "/" .. seedStats.generation .. "/" .. seedStats.uses)

  G.search = brain:name(steam):sub(1, 2):lower()
  G.layoutDirty = true
  Game.update(1 / 60)
  local firstName = G.cells[1] and brain.lower[G.cells[1].id] or ""
  check("test_search_prefix", firstName:sub(1, #G.search) == G.search, firstName)
  local before = #G.items
  local planted = Game.plantTopMatch()
  check("test_enter_plants", planted and #G.items == before + 1 and G.search == "", #G.items)

  local lg = love.graphics
  local canvas = lg.newCanvas(lg.getDimensions())
  lg.push("all")
  lg.setCanvas(canvas)
  for _ = 1, 3 do Game.update(1 / 60); Game.draw() end
  lg.pop()
  local pages = G.atlas and #G.atlas.pages or 0
  check("test_icon_atlas", pages == 1 and next(G.iconCache) ~= nil, pages)
  Save.erase()

  -- Reachability: random play should keep finding new things.
  Game.init(brain)
  G = Game.state()
  love.math.setRandomSeed(42)
  local crosses = 1500
  for _ = 1, crosses do
    local list = G.garden.discovered
    Game.combineIds(list[love.math.random(#list)], list[love.math.random(#list)])
    G.items = {}
  end
  info(t("test_reach_info", { n = crosses, found = #G.garden.discovered }))
  check("test_reach", #G.garden.discovered > 300, #G.garden.discovered)
  Save.erase()

  require("src.release_test").run(brain, check)
  print(t("test_summary", { passed = passed, failed = failed }))
  return failed == 0
end

function SelfTest.setupShot(brain)
  Save.erase()
  Game.init(brain)
  local G = Game.state()
  love.math.setRandomSeed(7)
  for _ = 1, 140 do
    local list = G.garden.discovered
    Game.combineIds(list[love.math.random(#list)], list[love.math.random(#list)])
  end
  G.items, G.banners = {}, {}
  local list = G.garden.discovered
  for i = 1, 8 do
    Game.spawn(list[#list - i * 3], 120 + ((i - 1) % 4) * 190, 220 + math.floor((i - 1) / 4) * 120 + (i % 2) * 30)
  end
  local count = #G.garden.discovered
  for a = 1, count do
    for b = a, count do
      if not G.garden.recipes[brain.key(list[a], list[b])] then
        Game.combineIds(list[a], list[b])
        if #G.garden.discovered > count then break end
        table.remove(G.items)
      end
    end
    if #G.garden.discovered > count then break end
  end
  if #G.garden.discovered == count then return end
  G.layoutDirty = true
  for i = #Petals.list, 1, -1 do
    if not Petals.list[i].ambient then table.remove(Petals.list, i) end
  end
  local it = G.items[#G.items]
  Petals.burst(it.x, it.y, 46, nil, 420)
end

return SelfTest
