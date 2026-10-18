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
  Save.writeHard(false)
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
  G.banners, G.floaters, G.newSet, G.flash = {}, {}, {}, {}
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
  local hardOn = G.garden.hard and #G.garden.discovered == seeds and Save.readHard()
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
    and not Save.readHard(), tostring(hardOn) .. "/" .. tostring(hardKept))
  Save.erase(true)
  Save.erase()
  Save.writeHard(false)
end

local function testIdle(brain, check)
  local Idle = require("src.idle")
  local idle = config.idle
  local G

  -- A normal garden with `n` discoveries (seeds first, then vocabulary fillers), freshly loaded.
  local function gardenWith(n, announced)
    Save.erase()
    G = Game.init(brain, false)
    for w = config.start_count + 1, brain.count do
      if #G.garden.discovered >= n then break end
      G.garden.known[w] = true
      table.insert(G.garden.discovered, w)
    end
    G.garden.idleAnnounced = announced
    assert(Game.save())
    G = Game.init(brain, false)
    G.items, G.banners = {}, {}
    return G
  end

  -- Two chips side by side, within pollen reach of each other.
  local function plantPair(a, b, ripe, gap)
    local ia = Game.spawn(a, 300, 420)
    local ib = Game.spawn(b, 600, 420)
    ib.x = ia.x + (ia.w + ib.w) / 2 + (gap or 20)
    ia.born, ib.born, ia.ripe, ib.ripe = -10, -10, ripe or 1, ripe or 1
    return ia, ib
  end

  local function untriedPair()
    local list = G.garden.discovered
    for i = #list, 1, -1 do
      for j = i, 1, -1 do
        if not G.garden.recipes[brain.key(list[i], list[j])] and not G.driftKeys[brain.key(list[i], list[j])] then
          return list[i], list[j]
        end
      end
    end
  end

  local function idleBanners()
    local n = 0
    for _, b in ipairs(G.banners) do if b.idle then n = n + 1 end end
    return n
  end

  -- Locked below the unlock count: nothing ripens, the panel says how far there is to go.
  gardenWith(idle.unlock - 1)
  local a, b = untriedPair()
  local pa, pb = plantPair(a, b, 0)
  Game.update(idle.ripen_time * 2)
  local panel = Game.idlePanel()
  check("test_idle_locked", pa.ripe == 0 and pb.ripe == 0 and #G.drifts == 0 and panel and panel.locked
    and Game.shop() == nil and idleBanners() == 0, pa.ripe)

  -- Reaching the unlock count announces pollen drift once.
  G.items = {}
  while #G.garden.discovered < idle.unlock do
    local x, y = untriedPair()
    Game.combineIds(x, y)
    G.items = {}
  end
  Game.update(0.01)
  Game.update(0.01)
  check("test_idle_unlock", idleBanners() == 1 and G.garden.idleAnnounced and Game.idlePanel() == nil
    and Game.shop() ~= nil, idleBanners())

  -- Ripening follows the garden's speed level.
  gardenWith(idle.unlock, true)
  Game.update(1 / 60)
  local single = Game.spawn(G.garden.discovered[1], 300, 420)
  single.ripe = 0
  Game.update(Idle.ripenTime(0) / 2)
  check("test_idle_ripen", math.abs(single.ripe - 0.5) < 1e-6 and #G.drifts == 0, single.ripe)

  -- Two ripe neighbours with an untried pair drift: the recipe is recorded, nectar is earned,
  -- the parents stay (unripe again), a new bloom is planted beside them, par is untouched.
  local spawned, spawnNear, driftOk, tries = false, false, true, 0
  while not spawned and tries < 20 do
    tries = tries + 1
    G.items, G.banners = {}, {}
    a, b = untriedPair()
    pa, pb = plantPair(a, b, 1)
    local nectar, crosses = G.garden.nectar, G.garden.quest and G.garden.quest.crosses
    local known = #G.garden.discovered
    Game.update(0)
    local started = #G.drifts == 1 and pa.drifts == 1 and pb.drifts == 1
    Game.update(idle.drift_time)
    local r = G.garden.recipes[brain.key(a, b)]
    local isNew = #G.garden.discovered == known + 1
    local earned = isNew and config.rarity[brain:rarity(r)].nectar or idle.nectar_known
    driftOk = driftOk and started and r ~= nil and #G.drifts == 0 and G.garden.nectar == nectar + earned
      and G.items[1] == pa and G.items[2] == pb and pa.ripe == 0 and pb.ripe == 0
      and (not crosses or G.garden.quest.crosses == crosses)
    if isNew then
      spawned = #G.items == 3 and G.items[3].id == r
      spawnNear = spawned and math.min(Idle.gap(G.items[3], pa), Idle.gap(G.items[3], pb)) <= idle.reach
      local driftBanner = false
      for _, bn in ipairs(G.banners) do driftBanner = driftBanner or (bn.id == r and bn.drifted) end
      spawned = spawned and driftBanner
    end
  end
  check("test_idle_drift", driftOk, tries)
  check("test_idle_spawn", spawned and spawnNear, tries)
  Game.update(0.01)
  renderTo("idle-drift.png")

  -- Far apart, or with an already tried pair, ripe chips do not drift.
  G.items = {}
  a, b = untriedPair()
  plantPair(a, b, 1, idle.reach + 30)
  local tried = G.garden.discovered[1]
  G.garden.recipes[brain.key(tried, tried)] = G.garden.recipes[brain.key(tried, tried)] or tried
  local before = 0
  for _ in pairs(G.garden.recipes) do before = before + 1 end
  plantPair(tried, tried, 1).y = 560
  G.items[#G.items].y = 560
  Game.update(idle.drift_time * 2)
  local after = 0
  for _ in pairs(G.garden.recipes) do after = after + 1 end
  check("test_idle_pairs", #G.drifts == 0 and after == before, after - before)

  -- A parent removed mid-flight cancels the drift without spending the pair.
  G.items = {}
  a, b = untriedPair()
  pa = plantPair(a, b, 1)
  Game.update(0)
  table.remove(G.items, 1)
  Game.update(idle.drift_time)
  check("test_idle_cancel", G.garden.recipes[brain.key(a, b)] == nil and next(G.driftKeys) == nil
    and #G.drifts == 0)

  -- The upgrade shop opens from its tab over the vault, takes the vault's clicks while open,
  -- and closes with Escape or when typing a search; whether it is open is remembered.
  G.items = {}
  local function clickAt(x, y)
    Game.mousepressed((x + 4) * theme.scale, (y + 4) * theme.scale, 1)
    Game.mousereleased((x + 4) * theme.scale, (y + 4) * theme.scale, 1)
  end
  local shop = Game.shop()
  local closedAtStart = not shop.open and shop.k == 0
  clickAt(shop.tab.x, shop.tab.y)
  Game.update(0.5)
  shop = Game.shop()
  local opened = shop.open and shop.k == 1 and #shop.rows == #Idle.upgrades
  G.layoutDirty = true
  Game.update(0)
  local cell = G.cells[1]
  local sg = { x = shop.x + 30, y = 210 } -- where the vault grid sits under the shop
  clickAt(sg.x, sg.y)
  local covered = G.drag == nil and cell ~= nil
  Game.keypressed("escape")
  local escaped = not G.settings.shopOpen
  clickAt(shop.tab.x, shop.tab.y)
  Game.textinput("a")
  local typedClosed = not G.settings.shopOpen and G.search == "a"
  Game.keypressed("escape")
  clickAt(shop.tab.x, shop.tab.y)
  Game.update(0.5)
  assert(Game.save())
  check("test_idle_shop", closedAtStart and opened and covered and escaped and typedClosed
    and require("src.settings").read().shopOpen,
    tostring(opened) .. "/" .. tostring(covered) .. "/" .. tostring(escaped) .. "/" .. tostring(typedClosed))

  -- Upgrades are bought from the shop's rows.
  local function clickPanel(key)
    for _, row in ipairs(Game.shop().rows) do
      if row.key == key then return clickAt(row.button.x, row.button.y) end
    end
    error("Missing upgrade row: " .. key)
  end
  local cost = Idle.cost("speed", 0)
  G.garden.nectar, G.toast = cost - 1, nil
  clickPanel("speed")
  local refused = G.garden.speed == 0 and G.garden.nectar == cost - 1 and G.toast ~= nil
  G.garden.nectar = cost
  clickPanel("speed")
  check("test_idle_speed", refused and G.garden.speed == 1 and G.garden.nectar == 0
    and Idle.ripenTime(1) < Idle.ripenTime(0), G.garden.speed)

  -- Every upgrade can be bought level by level until its button reports it is maxed out.
  local levelsOk = true
  for _, key in ipairs(Idle.upgrades) do
    while Idle.cost(key, G.garden[key]) do
      local level = G.garden[key]
      G.garden.nectar = Idle.cost(key, level)
      clickPanel(key)
      levelsOk = levelsOk and G.garden[key] == level + 1 and G.garden.nectar == 0
    end
    G.garden.nectar = 99999
    clickPanel(key)
    levelsOk = levelsOk and G.garden[key] == Idle.maxLevel(key) and G.garden.nectar == 99999
  end
  local maxedOk = true
  for _, row in ipairs(Game.shop().rows) do
    maxedOk = maxedOk and row.button.cost == nil and row.button.label == t("shop_max") and row.level == row.max
  end
  check("test_idle_upgrades", levelsOk and maxedOk and config.idle.chain_costs[1] == 500
    and config.idle.shuffle_costs[1] == 300)
  for _, key in ipairs(Idle.upgrades) do G.garden[key] = 0 end

  -- A ripe bloom pollinates up to 1 + spread ripe neighbours at once, each its own cross.
  local function untriedWith(center, n)
    local out = {}
    for i = #G.garden.discovered, 1, -1 do
      local w = G.garden.discovered[i]
      if #out == n then break end
      if w ~= center and not G.garden.recipes[brain.key(center, w)] then out[#out + 1] = w end
    end
    return out
  end
  G.items, G.garden.spread = {}, 2
  local center = G.garden.discovered[#G.garden.discovered]
  local others = untriedWith(center, 3)
  local hub = Game.spawn(center, 420, 420)
  hub.ripe, hub.born = 1, -10
  local around = {}
  for i, w in ipairs(others) do
    local it = Game.spawn(w, 420, 420)
    it.x = (i == 1) and hub.x - (hub.w + it.w) / 2 - 20 or (i == 2) and hub.x + (hub.w + it.w) / 2 + 20 or hub.x
    it.y = (i == 3) and hub.y + hub.h + 20 or hub.y
    it.ripe, it.born = 1, -10
    around[i] = it
  end
  Game.update(0)
  local spreadStart = #G.drifts == 3 and hub.drifts == 3
  Game.update(idle.drift_time)
  local spreadDone = hub.drifts == 0 and #G.drifts == 0
  for _, w in ipairs(others) do spreadDone = spreadDone and G.garden.recipes[brain.key(center, w)] ~= nil end
  check("test_idle_spread", spreadStart and spreadDone, #G.drifts)
  G.garden.spread = 0

  -- Yield adds nectar to every drift; chain makes drift-grown blooms start ripe.
  G.garden.yield, G.garden.chain = 2, 1
  local yieldOk, chainOk, chainTries = true, false, 0
  while not chainOk and chainTries < 20 do
    chainTries = chainTries + 1
    G.items, G.banners = {}, {}
    a, b = untriedPair()
    pa, pb = plantPair(a, b, 1)
    local nectar, known = G.garden.nectar, #G.garden.discovered
    Game.update(0)
    Game.update(idle.drift_time)
    local r = G.garden.recipes[brain.key(a, b)]
    local isNew = #G.garden.discovered == known + 1
    local base = isNew and config.rarity[brain:rarity(r)].nectar or idle.nectar_known
    yieldOk = yieldOk and G.garden.nectar == nectar + base + 2
    chainOk = isNew and #G.items == 3 and G.items[3].ripe == 1
  end
  check("test_idle_yield", yieldOk, G.garden.nectar)
  check("test_idle_chain", chainOk, chainTries)
  G.garden.yield, G.garden.chain = 0, 0

  -- Shuffle swaps a stalled garden's chips around, but only once it is bought.
  local function stalledGarden()
    G.items, G.floaters = {}, {}
    a, b = untriedPair()
    plantPair(a, b, 1, idle.reach + 40)
  end
  stalledGarden()
  Game.update(idle.shuffle_delay + 0.1)
  local unbought = G.items[1].tx == nil and G.items[2].tx == nil
  G.garden.shuffle = 1
  stalledGarden()
  Game.update(idle.shuffle_delay / 2)
  local waited = G.items[1].tx == nil
  Game.update(idle.shuffle_delay / 2 + 0.1)
  local moved = G.items[1].tx ~= nil and G.items[2].tx ~= nil and G.stallTime == 0
  -- Nothing to gain (every pair in the garden tried): no shuffling.
  G.items, G.floaters = {}, {}
  local tried2 = G.garden.discovered[1]
  G.garden.recipes[brain.key(tried2, tried2)] = G.garden.recipes[brain.key(tried2, tried2)] or tried2
  plantPair(tried2, tried2, 1, idle.reach + 40)
  Game.update(idle.shuffle_delay + 0.1)
  local idleWhenDone = G.items[1].tx == nil and #G.floaters == 0
  check("test_idle_shuffle", unbought and waited and moved and idleWhenDone,
    tostring(unbought) .. "/" .. tostring(waited) .. "/" .. tostring(moved) .. "/" .. tostring(idleWhenDone))
  G.garden.shuffle = 0

  -- A hint names the next cross of the quest's chain; it costs nectar and clears once grown.
  Game.rollQuest()
  local q = G.garden.quest
  G.garden.nectar = idle.hint_cost
  local card = Game.questCard()
  local hb = card.hint
  if hb then
    Game.mousepressed((hb.x + 4) * theme.scale, (hb.y + 4) * theme.scale, 1)
    Game.mousereleased((hb.x + 4) * theme.scale, (hb.y + 4) * theme.scale, 1)
  end
  local hint = q and q.hint
  local hintOk = hint ~= nil and G.garden.nectar == 0 and G.garden.known[hint[1]] and G.garden.known[hint[2]]
    and not G.garden.known[hint[3]]
  local hintSaved = hint and { hint[1], hint[2], hint[3] }
  check("test_idle_hint_buy", hintOk, q and brain:name(q.target))

  -- Nectar, speed, ripeness, the hint and the quest chain survive a reload.
  G.items = {}
  Game.spawn(G.garden.discovered[2], 320, 430).ripe = 0.5
  G.garden.nectar = 7
  local levels = { speed = 1, spread = 2, yield = 3, chain = 1, shuffle = 1 }
  for key, level in pairs(levels) do G.garden[key] = level end
  local chainLen = G.questChain and #G.questChain or 0
  assert(Game.save())
  G = Game.init(brain, false)
  q = G.garden.quest
  local levelsKept = true
  for key, level in pairs(levels) do levelsKept = levelsKept and G.garden[key] == level end
  check("test_idle_save", G.garden.nectar == 7 and levelsKept and G.garden.idleAnnounced
    and #G.items == 1 and math.abs(G.items[1].ripe - 0.5) < 1e-3
    and q and q.hint and hintSaved and q.hint[3] == hintSaved[3]
    and G.questChain and #G.questChain == chainLen, G.garden.nectar)
  -- The first pollen drift saves had only nectar, speed and the unlock flag.
  local Storage = require("src.storage")
  assert(Storage.write("old-drift.sav", "V\t1\nD\tWater\nP\t12\t2\t1\n"))
  local oldFile = config.save_file
  config.save_file = "old-drift.sav"
  local old = Save.read(brain)
  config.save_file = oldFile
  Storage.erase("old-drift.sav")
  check("test_idle_save_old", old and old.nectar == 12 and old.speed == 2 and old.idleAnnounced
    and old.spread == 0 and old.yield == 0 and old.chain == 0 and old.shuffle == 0)
  for key in pairs(levels) do G.garden[key] = 0 end

  if hintSaved then
    local r = Game.combineIds(hintSaved[1], hintSaved[2])
    check("test_idle_hint_grow", r == hintSaved[3] and q.hint == nil, brain:name(r))
  else
    check("test_idle_hint_grow", false, "no hint")
  end

  -- A chain whose next step now grows something else gives no hint and costs nothing.
  local x, y = untriedPair()
  local wrong = Game.combineIds(x, y)
  local ghost
  for w = brain.count, 1, -1 do
    if not G.garden.known[w] and w ~= wrong then ghost = w; break end
  end
  G.questChain = { { x, y, ghost } }
  q.hint, q.done = nil, false
  G.garden.nectar = idle.hint_cost
  check("test_idle_hint_cold", not Game.buyHint() and G.garden.nectar == idle.hint_cost and q.hint == nil)

  -- Hard mode has no pollen drift.
  Save.erase(true)
  G = Game.init(brain, true)
  for w = config.start_count + 1, brain.count do
    if #G.garden.discovered >= idle.unlock + 5 then break end
    G.garden.known[w] = true
    table.insert(G.garden.discovered, w)
  end
  G.items = {}
  a, b = G.garden.recent[1], G.garden.recent[2]
  pa, pb = plantPair(a, b, 0)
  Game.update(idle.ripen_time * 2)
  check("test_idle_hard", pa.ripe == 0 and #G.drifts == 0 and Game.idlePanel() == nil and Game.shop() == nil
    and not Game.questCard().hint, pa.ripe)
  Save.erase(true)
  Save.writeHard(false)

  -- RESET clears nectar and speed along with the garden.
  G = Game.init(brain, false)
  G.items = {}
  for _, bt in ipairs(Game.buttons()) do
    if bt.key == "reset" then Game.mousepressed((bt.x + 5) * theme.scale, (bt.y + 5) * theme.scale, 1) end
  end
  Game.keypressed("tab")
  Game.keypressed("return")
  local levelsCleared = true
  for _, key in ipairs(Idle.upgrades) do levelsCleared = levelsCleared and G.garden[key] == 0 end
  check("test_idle_reset", G.garden.nectar == 0 and levelsCleared and not G.garden.idleAnnounced
    and #G.drifts == 0, G.garden.nectar)
  Save.erase()
end

function SelfTest.run(brain)
  assert(require("src.storage").erase("settings.sav"))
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
  testQuest(brain, check)
  testHard(brain, check)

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

  testIdle(brain, check)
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
  -- Pollen drift: chips at assorted ripeness, and two neighbours that ripen and start drifting
  -- pollen shortly before the screenshot is taken.
  G.garden.idleAnnounced, G.garden.nectar, G.garden.speed = true, 37, 1
  for i = 1, 8 do
    local it = Game.spawn(list[#list - i * 3], 120 + ((i - 1) % 4) * 190, 230 + math.floor((i - 1) / 4) * 130 + (i % 2) * 30)
    it.ripe = 0.1 + 0.09 * i
  end
  local a, b = G.items[1], G.items[2]
  b.x = a.x + (a.w + b.w) / 2 + 26
  a.ripe, b.ripe = 0.97, 0.97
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
  local r = G.garden.discovered[#G.garden.discovered]
  G.newSet = { [r] = true }
  G.layoutDirty = true
  for i = #Petals.list, 1, -1 do
    if not Petals.list[i].ambient then table.remove(Petals.list, i) end
  end
  local it = G.items[#G.items]
  Petals.burst(it.x, it.y, 46, nil, 420)
end

return SelfTest
