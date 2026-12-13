local config = require("src.config")
local i18n = require("src.i18n")

-- LOVE 11's Windows runtime is DPI-unaware, so Windows bitmap-stretches the window and `highdpi`
-- does nothing. SDL's DPI scaling hint makes it per-monitor aware with window sizes in points and a
-- pixel-sized backbuffer, which LOVE reports through getDPIScale(). Must run before video init.
local function enableWindowsDPIScaling()
  if not (jit and jit.os == "Windows") then return end
  pcall(function()
    local ffi = require("ffi")
    ffi.cdef("int SDL_SetHint(const char *name, const char *value);")
    ffi.load("SDL2").SDL_SetHint("SDL_WINDOWS_DPI_SCALING", "1")
  end)
end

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
  enableWindowsDPIScaling()
  t.window.msaa = 4
  t.window.vsync = 1
  t.modules.joystick = false
  t.modules.physics = false
  t.modules.video = false
end
