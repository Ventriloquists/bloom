-- Procedural flowers. Each element's flower is derived from the principal components of its
-- embedding, so related concepts bloom in related colours and shapes.
local theme = require("src.theme")

local Flower = {}

local cache = {}

local function hsl(h, s, l)
  h = h % 1
  local function f(n)
    local k = (n + h * 12) % 12
    local a = s * math.min(l, 1 - l)
    return l - a * math.max(-1, math.min(k - 3, 9 - k, 1))
  end
  return { f(0), f(8), f(4), 1 }
end
Flower.hsl = hsl

function Flower.styleFor(brain, id)
  local s = cache[id]
  if s then return s end
  local p1, p2, p3 = brain:styleOf(id)
  local hue = (math.atan2(p2, p1) / (2 * math.pi)) % 1
  local radial = math.min(1, math.sqrt(p1 * p1 + p2 * p2))
  local petals = 4 + math.floor((p3 + 1) * 0.5 * 6.99)
  s = {
    petals = petals,
    petal = hsl(hue, 0.78 + 0.2 * radial, 0.62),
    inner = hsl(hue + 0.08, 0.85, 0.78),
    center = hsl(hue + 0.5, 0.9, 0.55),
    length = 0.95 + 0.25 * math.abs(p3),
    width = 0.32 + 0.22 * (1 - math.abs(p3)),
    layered = radial > 0.55,
    spin = (id * 0.618) % 1 * math.pi * 2,
  }
  cache[id] = s
  return s
end

-- Draws a flower centred on (x, y) with radius r. `outline` is the stroke width in pixels.
function Flower.draw(style, x, y, r, rot, outline)
  outline = outline or math.max(1.5, r * 0.09)
  local lg = love.graphics
  lg.push()
  lg.translate(x, y)
  lg.rotate((rot or 0) + style.spin)
  lg.setLineWidth(outline)
  local n = style.petals
  local pl, pw = r * 0.42 * style.length, r * 0.5 * style.width * (6 / n) ^ 0.35
  local function ring(len, wid, color, offset)
    for i = 0, n - 1 do
      lg.push()
      lg.rotate(offset + i * (2 * math.pi / n))
      lg.setColor(color)
      lg.ellipse("fill", 0, -len, wid, len)
      lg.setColor(theme.ink)
      lg.ellipse("line", 0, -len, wid, len)
      lg.pop()
    end
  end
  ring(pl, pw, style.petal, 0)
  if style.layered then
    ring(pl * 0.62, pw * 0.7, style.inner, math.pi / n)
  end
  local cr = r * 0.27
  lg.setColor(style.center)
  lg.circle("fill", 0, 0, cr)
  lg.setColor(theme.ink)
  lg.circle("line", 0, 0, cr)
  lg.setColor(1, 1, 1, 0.75)
  lg.circle("fill", -cr * 0.3, -cr * 0.3, cr * 0.28)
  lg.pop()
end

return Flower
