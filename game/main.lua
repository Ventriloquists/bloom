local config = require("src.config")
local i18n = require("src.i18n")
local theme = require("src.theme")
local Brain = require("src.brain")
local Sound = require("src.sound")
local Game = require("src.game")

local mode = "play"
local shot = { t = 0 }

local function hasFlag(args, flag)
  for _, a in ipairs(args or {}) do
    if a == flag then return true end
  end
  return false
end

function love.load(args)
  local selftest, doShot = hasFlag(args, "--selftest"), hasFlag(args, "--shot")
  if selftest or doShot then
    love.filesystem.setIdentity(config.test_identity)
    Sound.muted = true
  end
  love.keyboard.setKeyRepeat(true)
  theme.load()
  Sound.load()
  local brain = Brain.new()
  for _, w in ipairs(brain.warnings) do print(w) end

  if selftest then
    local ok = require("src.selftest").run(brain)
    love.event.quit(ok and 0 or 1)
    mode = "quit"
  elseif doShot then
    mode = "shot"
    require("src.selftest").setupShot(brain)
  else
    Game.init(brain)
    if not Game.state().settings.helpSeen then Game.openHelp(true) end
  end
end

function love.update(dt)
  if mode == "quit" then return end
  Game.update(dt)
  if mode == "shot" then
    shot.t = shot.t + dt
    if shot.t > 1.2 and not shot.taken then
      shot.taken = true
      love.graphics.captureScreenshot(function(img)
        img:encode("png", "shot.png")
        print(i18n.t("test_shot_saved", { path = love.filesystem.getSaveDirectory() .. "/shot.png" }))
        love.event.quit(0)
      end)
    end
  end
end

function love.draw()
  if mode == "quit" then return end
  Game.draw()
end

function love.mousepressed(x, y, button) if mode ~= "quit" then Game.mousepressed(x, y, button) end end
function love.mousereleased(x, y, button) if mode ~= "quit" then Game.mousereleased(x, y, button) end end
function love.wheelmoved(x, y) if mode ~= "quit" then Game.wheelmoved(x, y) end end
function love.textinput(text) if mode ~= "quit" then Game.textinput(text) end end
function love.keypressed(key, _, isrepeat) if mode ~= "quit" then Game.keypressed(key, isrepeat) end end
function love.resize() if mode ~= "quit" then Game.resize() end end
function love.focus(focused) if mode == "play" then Game.focus(focused) end end

function love.quit()
  if mode == "play" then
    Game.cancelDrag()
    if not Game.save() then
      local choice = love.window.showMessageBox(i18n.t("save_quit_title"), i18n.t("save_quit_body"),
        { i18n.t("btn_resume"), i18n.t("btn_quit_unsaved"), enterbutton = 1, escapebutton = 1 }, "warning")
      return choice ~= 2
    end
  end
end
