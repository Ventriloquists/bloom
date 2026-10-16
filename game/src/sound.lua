-- Tiny procedural sound effects (no audio assets needed).
local Sound = { muted = false }

local RATE = 44100

local function synth(duration, fn)
  local n = math.floor(duration * RATE)
  local sd = love.sound.newSoundData(n, RATE, 16, 1)
  for i = 0, n - 1 do
    local t = i / RATE
    sd:setSample(i, math.max(-1, math.min(1, fn(t, t / duration))))
  end
  return love.audio.newSource(sd, "static")
end

function Sound.load()
  local tau = math.pi * 2
  Sound.sources = {
    pick = synth(0.07, function(t, p)
      return math.sin(tau * (520 + 400 * p) * t) * (1 - p) ^ 2 * 0.35
    end),
    drop = synth(0.09, function(t, p)
      return math.sin(tau * (420 - 180 * p) * t) * (1 - p) ^ 2 * 0.3
    end),
    pop = synth(0.16, function(t, p)
      local f = 300 + 900 * (1 - p) ^ 3
      return math.sin(tau * f * t) * (1 - p) ^ 1.5 * 0.45
    end),
    bloom = synth(0.9, function(t, p)
      local env = math.min(1, t * 60) * (1 - p) ^ 2
      local s = 0
      local notes = { 523.25, 659.25, 783.99, 1046.5 }
      for k, f in ipairs(notes) do
        local start = (k - 1) * 0.07
        if t > start then
          s = s + math.sin(tau * f * (t - start)) * math.exp(-(t - start) * 4) * 0.22
        end
      end
      return s * env * 1.6
    end),
    -- Milestone fanfare: a bright rising arpeggio over a soft fifth.
    fanfare = synth(1.4, function(t, p)
      local s = 0
      local notes = { 392.0, 523.25, 659.25, 783.99, 1046.5, 1318.5 }
      for k, f in ipairs(notes) do
        local start = (k - 1) * 0.09
        if t > start then
          local dt = t - start
          s = s + (math.sin(tau * f * dt) + 0.3 * math.sin(tau * f * 2 * dt)) * math.exp(-dt * 3.2) * 0.16
        end
      end
      s = s + (math.sin(tau * 261.63 * t) + math.sin(tau * 392.0 * t)) * 0.07 * math.min(1, t * 8)
      return s * (1 - p) ^ 1.5 * math.min(1, t * 80)
    end),
    poof = synth(0.12, function(_, p)
      return (love.math.random() * 2 - 1) * (1 - p) ^ 3 * 0.25
    end),
  }
end

function Sound.play(name, pitch)
  if Sound.muted or not Sound.sources then return end
  local src = Sound.sources[name]
  if not src then return end
  src = src:clone()
  src:setPitch(pitch or (0.95 + love.math.random() * 0.1))
  src:play()
end

return Sound
