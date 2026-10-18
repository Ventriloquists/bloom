local config = require("src.config")
local Game = require("src.game")
local Save = require("src.save")
local Storage = require("src.storage")
local Settings = require("src.settings")
local Dialog = require("src.dialog")
local Petals = require("src.petals")
local theme = require("src.theme")
local t = require("src.i18n").t

local Test = {}

-- Clicks a point given in UI units (the game takes window coordinates).
local function click(x, y)
  Game.mousepressed(x * theme.scale, y * theme.scale, 1)
  Game.mousereleased(x * theme.scale, y * theme.scale, 1)
end

local function press(key)
  for _, b in ipairs(Game.buttons()) do
    if b.key == key then Game.mousepressed((b.x + 5) * theme.scale, (b.y + 5) * theme.scale, 1); return end
  end
  error("Missing toolbar button: " .. key)
end

local function screenshot(name)
  local lg = love.graphics
  local canvas = lg.newCanvas(lg.getDimensions())
  lg.push("all")
  lg.setCanvas(canvas)
  Game.draw()
  lg.pop()
  canvas:newImageData():encode("png", name)
end

function Test.run(brain, check)
  assert(Save.erase())
  assert(Storage.erase("settings.sav"))
  local G = Game.init(brain, false)
  Game.openHelp(true)
  local search, items = G.search, #G.items
  Game.textinput("water")
  Game.mousepressed(30, 30, 1)
  check("test_help_modal", G.dialog and G.search == search and #G.items == items)
  Game.keypressed("return")
  assert(Game.save())
  check("test_help_saved", not G.dialog and Settings.read().helpSeen)

  Game.openHelp()
  Game.keypressed("tab")
  Game.keypressed("return")
  Game.combineIds(1, 2)
  Game.update(0.01)
  check("test_reduced_motion", G.settings.reducedMotion and Petals.reducedMotion and #Petals.list == 0)
  Game.keypressed("escape")
  assert(Game.save())
  G = Game.init(brain, false)
  check("test_settings_saved", G.settings.reducedMotion and G.settings.helpSeen)

  local oldN = #G.garden.discovered
  press("reset")
  Game.keypressed("return", true)
  check("test_reset_repeat", G.dialog ~= nil and #G.garden.discovered == oldN)
  Game.keypressed("return")
  check("test_reset_cancel", not G.dialog and #G.garden.discovered == oldN)
  press("reset")
  Game.keypressed("tab")
  Game.keypressed("return")
  check("test_reset_safe", #G.garden.discovered == config.start_count and G.settings.reducedMotion
    and #Save.read(brain).discovered == config.start_count)

  local realWrite = love.filesystem.write
  love.filesystem.write = function() return nil, "simulated full disk" end
  local ok, err = pcall(function()
    local result = Game.save()
    check("test_save_failure", not result and G.saveError and G.saveTimer == 5)
    local state = G
    check("test_mode_save_failure", Game.setHard(true) == false and Game.state() == state and not state.garden.hard)
    check("test_mode_save_failure", Game.setAnti(true) == false and Game.state() == state and not state.garden.anti)
    Game.combineIds(1, 2)
    local before = #G.garden.discovered
    press("reset")
    Game.keypressed("tab")
    Game.keypressed("return")
    check("test_reset_save_failure", #G.garden.discovered == before and G.saveError ~= nil)
  end)
  love.filesystem.write = realWrite
  assert(ok, err)
  assert(Game.save())
  check("test_save_retry", not G.saveError and not G.saveTimer)

  assert(Game.save())
  assert(love.filesystem.write(config.save_file, "BLOOMCRAFT\t1\tbroken\n"))
  local recovered, readErr, fromBackup = Save.read(brain)
  check("test_save_recovery", recovered and not readErr and fromBackup
    and #recovered.discovered == #G.garden.discovered)
  G = Game.init(brain, false)
  check("test_save_recovery_notice", G.saveNotice ~= nil)
  assert(Game.save())
  local backup = love.filesystem.read(config.save_file .. ".bak")
  assert(love.filesystem.write(config.save_file, "damaged"))
  assert(love.filesystem.write(config.save_file .. ".bak", "damaged"))
  local bad, badErr = Save.read(brain)
  check("test_save_corrupt", not bad and badErr ~= nil)
  assert(love.filesystem.write(config.save_file .. ".bak", backup))
  assert(Game.save())
  assert(Storage.write(config.save_file, "V\t1\nC\tWater\t1e999\t0\n"))
  local invalid, invalidErr = Save.read(brain)
  check("test_save_coordinates", not invalid and invalidErr ~= nil)
  assert(Game.save())

  assert(Save.erase())
  assert(love.filesystem.write(config.save_file, "V\t1\nD\tWater\nC\tWater\t200\t400\n"))
  local legacy = Save.read(brain)
  check("test_save_legacy", legacy and legacy.discovered[1] == 1 and #legacy.items == 1)
  assert(Game.save())

  Game.textinput(string.rep("x", 200))
  check("test_search_limit", #G.search == 96)
  Game.keypressed("escape")
  local it = Game.spawn(1, 250, 420)
  Game.mousepressed(it.x, it.y, 1)
  it.x, it.y = 10, 10
  Game.keypressed("escape")
  check("test_drag_cancel", not G.drag and it.x == 250 and it.y == 420)

  local a, b = Game.spawn(1, 200, 400), Game.spawn(2, 240, 400)
  a.merging, b.merging = true, true
  G.merges = { { a = a, b = b, t = 0, mx = 220, my = 400, ax = a.x, ay = a.y, bx = b.x, by = b.y } }
  local before = #G.items
  assert(Game.save())
  check("test_save_pending_merge", #G.merges == 0 and #G.items == before - 1
    and #Save.read(brain).items == #G.items)

  local W, H, flags = love.window.getMode()
  for _, size in ipairs({ { 960, 600 }, { 1360, 840 } }) do
    assert(love.window.setMode(size[1], size[2], flags))
    Game.resize()
    Game.update(0.01)
    local width, height = theme.size()
    local small = size[1] < config.ui.ref_width or size[2] < config.ui.ref_height
    check("test_ui_scale", small == (theme.scale < 1) and theme.scale >= config.ui.min_scale
      and width >= size[1] and height >= size[2], theme.scale)
    local cw = width - math.max(330, math.min(460, math.floor(width * 0.3)))
    local fits = true
    for _, button in ipairs(Game.buttons()) do
      fits = fits and button.x >= 0 and button.y >= 0
        and button.x + button.w <= cw and button.y + button.h <= height
    end
    check("test_toolbar_fits", fits, width .. "x" .. height)
    G.items, G.banners = {}, {}
    Game.spawn(1, 230, 400)
    Game.spawn(2, 400, 430)
    screenshot("release-" .. size[1] .. ".png")

    -- The quest card stays in the top band of the garden (over the title if need be) and can
    -- be minimized from its corner toggle and expanded again from anywhere on the card.
    local card = Game.questCard()
    check("test_quest_top", G.garden.quest and card.y < 40 and card.x >= 0 and card.x + card.w <= cw,
      card.x .. "," .. card.y)
    click(card.toggle.x + 4, card.toggle.y + 4)
    local mini = Game.questCard()
    assert(Game.save())
    local saved = Settings.read().questMin
    screenshot("release-quest-min-" .. size[1] .. ".png")
    click(mini.x + 40, mini.y + mini.h - 8)
    check("test_quest_minimize", mini.min and mini.h < card.h and not mini.button and saved
      and not G.settings.questMin and not Game.questCard().min and Game.questCard().h == card.h, mini.h)

    Game.openHelp(true)
    local dialog = Dialog.layout(Game.dialogSpec())
    check("test_help_fits", dialog.y >= 12 and dialog.y + dialog.h <= height - 12, dialog.h)
    screenshot("release-help-" .. size[1] .. ".png")
    Game.keypressed("escape")
    press("reset")
    screenshot("release-reset-" .. size[1] .. ".png")
    Game.keypressed("escape")

    for _, hard in ipairs({ false, true }) do
      assert(Game.setAnti(true) ~= false)
      assert(Game.setHard(hard) ~= false)
      G = Game.state()
      Game.update(0.01)
      local subtitle = t(hard and "subtitle_anti_hard" or "subtitle_anti", { n = config.hard.window })
      local antiFits = theme.fonts.banner:getWidth(t("title_anti")) + 35 <= cw
        and theme.fonts.body:getWidth(subtitle) + 54 <= cw
      for _, b in ipairs(Game.buttons()) do
        antiFits = antiFits and b.x >= 0 and b.y >= 0 and b.x + b.w <= cw and b.y + b.h <= height
      end
      check("test_anti_layout", antiFits, size[1] .. "/" .. tostring(hard))
      Game.combineIds(1, 2)
      G.banners = {}
      screenshot("release-anti" .. (hard and "-hard-" or "-") .. size[1] .. ".png")
      press("reset")
      check("test_anti_reset_label", Game.dialogSpec().body:find(Game.modeName(), 1, true) ~= nil)
      Game.keypressed("escape")
    end
    assert(Game.setAnti(false))
    assert(Game.setHard(false))
    G = Game.state()
  end
  assert(love.window.setMode(W, H, flags))
  Game.resize()
  assert(Save.erase())
  assert(Save.erase(true))
  assert(Save.erase(false, true))
  assert(Save.erase(true, true))
  assert(Storage.erase("settings.sav"))
  Petals.reducedMotion = false
end

return Test
