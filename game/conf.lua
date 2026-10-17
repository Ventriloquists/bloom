local config = require("src.config")
local i18n = require("src.i18n")

function love.conf(t)
  t.identity = config.identity
  t.version = "11.4"
  t.window.title = i18n.t("window_title")
  t.window.width = 1360
  t.window.height = 840
  t.window.minwidth = 960
  t.window.minheight = 600
  t.window.resizable = true
  t.window.highdpi = true
  t.window.msaa = 4
  t.window.vsync = 1
  t.modules.joystick = false
  t.modules.physics = false
  t.modules.video = false
end
