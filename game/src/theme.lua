-- Palette, fonts and the chunky neo-brutalist drawing primitives.
local config = require("src.config")

local theme = {
  ink     = { 0.10, 0.08, 0.14, 1 },
  paper   = { 1.00, 0.96, 0.88, 1 },
  cream   = { 1.00, 0.99, 0.95, 1 },
  pink    = { 1.00, 0.24, 0.50, 1 },
  yellow  = { 1.00, 0.79, 0.24, 1 },
  green   = { 0.18, 0.77, 0.56, 1 },
  violet  = { 0.48, 0.17, 0.75, 1 },
  orange  = { 1.00, 0.48, 0.00, 1 },
  sky     = { 0.42, 0.75, 1.00, 1 },
  white   = { 1, 1, 1, 1 },
  dot     = { 0.10, 0.08, 0.14, 0.10 },
  border  = 3,
  shadow  = 5,
  radius  = 12,
}

function theme.load()
  local function font(path, size)
    if love.filesystem.getInfo(path) then
      return love.graphics.newFont(path, size)
    end
    return love.graphics.newFont(size)
  end
  theme.fonts = {
    hero    = font(config.fonts.display, 54),
    banner  = font(config.fonts.display, 40),
    heading = font(config.fonts.display, 24),
    button  = font(config.fonts.display, 15),
    sticker = font(config.fonts.display, 13),
    chip    = font(config.fonts.body, 15),
    body    = font(config.fonts.body, 14),
    small   = font(config.fonts.body, 12),
  }
end

function theme.color(c, a)
  love.graphics.setColor(c[1], c[2], c[3], a or c[4] or 1)
end

-- Ink or white, whichever reads better on `c`.
function theme.onColor(c)
  return (0.299 * c[1] + 0.587 * c[2] + 0.114 * c[3]) > 0.6 and theme.ink or theme.white
end

-- A bold card: hard offset shadow, flat fill, thick ink border.
function theme.card(x, y, w, h, fill, opts)
  opts = opts or {}
  local lg = love.graphics
  local r = opts.radius or theme.radius
  local sh = opts.shadow or theme.shadow
  if sh > 0 then
    theme.color(theme.ink)
    lg.rectangle("fill", x + sh, y + sh, w, h, r, r)
  end
  theme.color(fill)
  lg.rectangle("fill", x, y, w, h, r, r)
  theme.color(theme.ink)
  lg.setLineWidth(opts.border or theme.border)
  lg.rectangle("line", x, y, w, h, r, r)
end

-- Draw text with a solid offset "sticker" shadow.
function theme.shadowText(text, font, x, y, fill, offset, limit, align)
  local lg = love.graphics
  lg.setFont(font)
  offset = offset or 3
  theme.color(theme.ink)
  if limit then
    lg.printf(text, x + offset, y + offset, limit, align or "left")
    theme.color(fill)
    lg.printf(text, x, y, limit, align or "left")
  else
    lg.print(text, x + offset, y + offset)
    theme.color(fill)
    lg.print(text, x, y)
  end
end

return theme
