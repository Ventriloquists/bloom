-- Petal particles: ambient drifting petals and celebratory bursts.
local theme = require("src.theme")

local Petals = { list = {}, ambientTimer = 0 }

local palette = { theme.pink, theme.yellow, theme.violet, theme.orange, theme.sky, theme.white }

local function spawn(p)
  p.rot = p.rot or love.math.random() * math.pi * 2
  p.vr = p.vr or (love.math.random() - 0.5) * 4
  p.size = p.size or (5 + love.math.random() * 6)
  p.color = p.color or palette[love.math.random(#palette)]
  p.age = 0
  p.phase = love.math.random() * 10
  table.insert(Petals.list, p)
end

function Petals.burst(x, y, count, colors, speed)
  if Petals.reducedMotion then return end
  for _ = 1, count do
    local a = love.math.random() * math.pi * 2
    local v = (speed or 260) * (0.4 + love.math.random() * 0.8)
    spawn({
      x = x, y = y, vx = math.cos(a) * v, vy = math.sin(a) * v - 80,
      life = 0.9 + love.math.random() * 0.7, gravity = 380, drag = 2.2,
      color = colors and colors[love.math.random(#colors)] or nil,
    })
  end
end

function Petals.update(dt, w, h)
  if Petals.reducedMotion then
    Petals.list = {}
    return
  end
  Petals.ambientTimer = Petals.ambientTimer - dt
  if Petals.ambientTimer <= 0 then
    Petals.ambientTimer = 0.35 + love.math.random() * 0.4
    spawn({
      x = love.math.random() * w, y = -20, vx = 20 + love.math.random() * 30, vy = 35 + love.math.random() * 30,
      life = (h + 60) / 40, gravity = 0, drag = 0, ambient = true, size = 6 + love.math.random() * 5,
    })
  end
  local list = Petals.list
  for i = #list, 1, -1 do
    local p = list[i]
    p.age = p.age + dt
    if p.age >= p.life or p.y > h + 40 then
      table.remove(list, i)
    else
      if p.drag > 0 then
        local k = math.exp(-p.drag * dt)
        p.vx, p.vy = p.vx * k, p.vy * k
      end
      p.vy = p.vy + p.gravity * dt
      local sway = p.ambient and math.sin(p.age * 1.7 + p.phase) * 30 or 0
      p.x = p.x + (p.vx + sway) * dt
      p.y = p.y + p.vy * dt
      p.rot = p.rot + p.vr * dt
    end
  end
end

function Petals.draw()
  local lg = love.graphics
  lg.setLineWidth(1.5)
  for _, p in ipairs(Petals.list) do
    local fade = p.ambient and 0.85 or math.min(1, (p.life - p.age) * 2.5)
    lg.push()
    lg.translate(p.x, p.y)
    lg.rotate(p.rot)
    lg.scale(1, 0.55 + 0.45 * math.abs(math.sin(p.age * 3 + p.phase)))
    theme.color(p.color, fade)
    lg.ellipse("fill", 0, 0, p.size, p.size * 0.55)
    theme.color(theme.ink, fade)
    lg.ellipse("line", 0, 0, p.size, p.size * 0.55)
    lg.pop()
  end
end

return Petals
