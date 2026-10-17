local theme = require("src.theme")
local Dialog = {}

function Dialog.layout(spec)
  local W, H = love.graphics.getDimensions()
  local w = math.min(660, W - 48)
  local _, lines = theme.fonts.body:getWrap(spec.body, w - 56)
  local bodyH = #lines * theme.fonts.body:getHeight()
  local h = 112 + bodyH + math.ceil(#spec.buttons / 2) * 54
  local x, y = (W - w) / 2, (H - h) / 2
  local buttons = {}
  for i, b in ipairs(spec.buttons) do
    buttons[i] = { key = b.key, label = b.label, danger = b.danger,
      x = x + 28 + ((i - 1) % 2) * (w - 44) / 2,
      y = y + 88 + bodyH + math.floor((i - 1) / 2) * 54, w = (w - 68) / 2, h = 42 }
  end
  return { x = x, y = y, w = w, h = h, buttons = buttons }
end

function Dialog.hit(spec, x, y)
  for i, b in ipairs(Dialog.layout(spec).buttons) do
    if x >= b.x and x <= b.x + b.w and y >= b.y and y <= b.y + b.h then return i end
  end
end

function Dialog.draw(spec, selected)
  local lg = love.graphics
  local g = Dialog.layout(spec)
  theme.color(theme.ink, 0.72)
  lg.rectangle("fill", 0, 0, lg.getDimensions())
  theme.card(g.x, g.y, g.w, g.h, theme.cream, { shadow = 8 })
  theme.shadowText(spec.title, theme.fonts.heading, g.x + 28, g.y + 22, theme.pink, 1)
  lg.setFont(theme.fonts.body)
  theme.color(theme.ink)
  lg.printf(spec.body, g.x + 28, g.y + 66, g.w - 56)
  for i, b in ipairs(g.buttons) do
    local fill = b.danger and theme.pink or (i == selected and theme.yellow or theme.white)
    theme.card(b.x, b.y, b.w, b.h, fill, { shadow = 3, border = i == selected and 4 or 2 })
    theme.color(theme.onColor(fill))
    lg.setFont(theme.fonts.button)
    lg.printf(b.label, b.x, b.y + (b.h - theme.fonts.button:getHeight()) / 2, b.w, "center")
  end
end

return Dialog
