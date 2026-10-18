local Brain = require("src.brain")
local Game = require("src.game")
local Save = require("src.save")
local Quest = require("src.quest")
local Storage = require("src.storage")
local config = require("src.config")
local theme = require("src.theme")
local t = require("src.i18n").t

local Test = {}

local function press(key)
  for _, b in ipairs(Game.buttons()) do
    if b.key == key then
      Game.mousepressed((b.x + 5) * theme.scale, (b.y + 5) * theme.scale, 1)
      return
    end
  end
  error("Missing toolbar button: " .. key)
end

local function brute(brain, a, b, known)
  local q, norm = {}, 0
  for k = 1, brain.dim do
    q[k] = brain.vec[(a - 1) * brain.dim + k] + brain.vec[(b - 1) * brain.dim + k]
    norm = norm + q[k] * q[k]
  end
  norm = math.sqrt(norm)
  if norm < 1e-6 then norm = 1 end
  local best, distance = nil, -math.huge
  for w = 1, brain.count do
    if w ~= a and w ~= b and not (known and known(w)) then
      local s = 0
      for k = 1, brain.dim do s = s - brain.vec[(w - 1) * brain.dim + k] * q[k] end
      s = s / norm
      if s > distance then best, distance = w, s end
    end
  end
  return best
end

local function testGuidance(brain, check)
  local far, near, target = config.start_count + 1, config.start_count + 2, config.start_count + 3
  local fixture = setmetatable({
    similarity = function(_, id, goal)
      if id == goal then return 1 end
      if id == far then return -0.9 end
      if id == near then return 0.95 end
      return id == 2 and -0.2 or 0.4
    end,
    combine = function(_, a, b)
      if a == 1 and b == 2 then return far end
      if a == 1 and b == 1 then return near end
      return target
    end,
  }, { __index = brain })
  local ids = { 1, 2, near, far }
  local normal = Quest.closest(fixture, ids, target)
  local anti, score = Quest.closest(fixture, ids, target, true)
  local cold = Quest.warmth(Quest.score(fixture, target, target, true), true)
  local warm = Quest.warmth(score, true)
  check("test_anti_guidance", normal == near and anti == far and cold == 0
    and math.abs(warm - 0.95) < 1e-9 and Quest.warmth(0.5, true) == 0.5
    and Quest.warmth(1, true) == 1 and Quest.warmth(-1, true) == 0
    and Quest.warmth(2, true) == 1)

  for _, hard in ipairs({ false, true }) do
    assert(Save.erase(hard, true))
    local G = Game.init(fixture, hard, true)
    G.garden.quest = { target = target, par = 3, crosses = 0, done = false }
    assert(Game.save())
    G = Game.init(fixture, hard, true)
    local initial = G.questBest.id == 2
    Game.combineIds(1, 2)
    local further = G.questBest.id == far and not G.garden.quest.done
      and #G.floaters == 1 and G.floaters[1].text == t("float_further")
    G.floaters = {}
    Game.combineIds(1, 1)
    check("test_anti_guidance_live", initial and further and G.questBest.id == far
      and #G.floaters == 0 and not G.garden.quest.done)
    assert(Game.save())
    G = Game.init(fixture, hard, true)
    check("test_anti_guidance_reload", G.questBest.id == far and math.abs(G.questBest.s - 0.95) < 1e-9)

    if hard then
      -- Fill the window with the best hint oldest, then evict it by replaying a cached cross.
      G.garden.recent = { far, 1, 2 }
      for id = target + 1, target + config.hard.window - 3 do
        G.garden.known[id] = true
        G.garden.discovered[#G.garden.discovered + 1] = id
        G.garden.recent[#G.garden.recent + 1] = id
      end
      assert(Game.save())
      G = Game.init(fixture, hard, true)
      Game.combineIds(1, 1)
      check("test_anti_guidance_window", not Game.usable(far) and G.garden.known[far]
        and G.questBest.id == 2 and math.abs(G.questBest.s - 0.6) < 1e-9)
    end
    Game.combineIds(2, 2)
    local done = G.garden.quest.done and G.garden.questsDone == 1 and G.questBest.id == target
      and Quest.warmth(G.questBest.s, true) == 1
    assert(Game.save())
    G = Game.init(fixture, hard, true)
    check("test_anti_guidance_reload", done and G.garden.quest.done and G.questBest.id == target
      and Quest.warmth(G.questBest.s, true) == 1)
    assert(Save.erase(hard, true))
  end
end

function Test.run(brain, check)
  testGuidance(brain, check)
  local exact, symmetric, excludes, rescue = true, true, true, true
  for i = 1, 16 do
    local a = i <= config.start_count and i or (i * 7919) % brain.count + 1
    local b = i % 3 == 0 and a or (i * 104729) % brain.count + 1
    local r = brain:combine(a, b, nil, false, true)
    exact = exact and r == brute(brain, a, b)
    symmetric = symmetric and r == brain:combine(b, a, nil, false, true)
    excludes = excludes and r ~= a and r ~= b
    local function known(w) return w == r or w == a or w == b end
    rescue = rescue and brain:combine(a, b, known, true, true) == brute(brain, a, b, known)
      and brain:combine(a, b, known, false, true) == r
  end
  check("test_anti_exact", exact)
  check("test_anti_symmetric", symmetric and excludes)
  check("test_anti_rescue_exact", rescue)

  local fixture = setmetatable({
    count = 7, dim = 8, vec = {}, hub = {}, family = {}, overrides = { [Brain.key(1, 2)] = 7 },
  }, Brain)
  for w, x in ipairs({ 1, 1, -1, -1, 0, 0, 1 }) do
    fixture.hub[w], fixture.family[w] = w * 100, 1
    for k = 1, fixture.dim do
      fixture.vec[(w - 1) * fixture.dim + k] = k == 1 and x or (k == 2 and (w == 5 or w == 6) and 1 or 0)
    end
  end
  fixture:buildBounds()
  local r, pinned = fixture:combine(1, 2, function() return true end, false, true)
  check("test_anti_unbiased", r == 3 and not pinned and fixture:combine(1, 2) == 7)
  check("test_anti_ties", fixture:combine(1, 3, nil, false, true) == 2
    and fixture:combine(3, 3, nil, false, true) == 1
    and fixture:combine(1, 2, function(w) return w <= 3 end, true, true) == 4)
  local ok, err = pcall(function() fixture:combine(1, 2, function() return true end, true, true) end)
  check("test_anti_no_candidate", not ok and tostring(err):find(t("err_no_candidate"), 1, true))

  local t0 = love.timer.getTime()
  for i = 1, 100 do brain:combine(i, i + 7, nil, false, true) end
  local ms = (love.timer.getTime() - t0) * 10
  check("test_anti_speed", ms < 50, string.format("%.2f ms", ms))

  local modes = { { false, false }, { true, false }, { true, true }, { false, true } }
  for _, mode in ipairs(modes) do assert(Save.erase(mode[1], mode[2])) end
  assert(Save.writeMode(false))
  Game.init(brain, false, false)
  local results = {}
  for i, mode in ipairs(modes) do
    if i == 2 then press("mode") elseif i == 3 then press("anti") elseif i == 4 then press("mode") end
    local G = Game.state()
    local result = Game.combineIds(1, 2)
    results[i] = result
    G.garden.questsDone = i
    G.garden.quest = { target = result, par = 1, crosses = 1, done = true }
    assert(Game.save())
    G = Game.init(brain)
    local savedMode = assert(Save.readMode())
    check("test_anti_modes", (G.garden.hard or false) == mode[1] and (G.garden.anti or false) == mode[2]
      and savedMode.hard == mode[1] and savedMode.anti == mode[2] and G.garden.questsDone == i
      and G.garden.quest.target == result and G.garden.recipes[Brain.key(1, 2)] == result
      and G.garden.firstFrom[result][1] == 1 and #G.items == 1
      and (not mode[1] or G.garden.recent[#G.garden.recent] == result), i)
  end
  press("anti")
  check("test_anti_restore", not Game.state().garden.anti and Game.state().garden.questsDone == 1
    and Game.combineIds(2, 1) == results[1] and results[1] ~= results[4])
  press("anti")
  press("reset")
  local named = Game.dialogSpec().body:find(t("mode_anti"), 1, true) ~= nil
  Game.keypressed("tab")
  Game.keypressed("return")
  local isolated = named and Game.state().garden.anti and #Game.state().garden.discovered == config.start_count
  for i = 1, 3 do isolated = isolated and Save.read(brain, modes[i][1], modes[i][2]).questsDone == i end
  check("test_anti_reset", isolated)

  local G = Game.state()
  local write = love.filesystem.write
  love.filesystem.write = function(path, data, size)
    if path == config.mode_file then return nil, "simulated mode write failure" end
    return write(path, data, size)
  end
  ok, err = pcall(function()
    check("test_anti_switch_failure", Game.setHard(true) == false and Game.state() == G and G.garden.anti
      and not G.garden.hard and Save.readMode().anti and not Save.readMode().hard
      and G.toast.text == t("mode_switch_failed"))
  end)
  love.filesystem.write = write
  assert(ok, err)
  local remove = love.filesystem.remove
  love.filesystem.remove = function(path)
    if path == config.mode_file then return nil, "simulated mode erase failure" end
    return remove(path)
  end
  ok, err = pcall(function()
    check("test_anti_switch_failure", Game.setAnti(false) == false and Game.state() == G and G.garden.anti
      and Save.readMode().anti and G.toast.text == t("mode_switch_failed"))
  end)
  love.filesystem.remove = remove
  assert(ok, err)
  assert(Save.erase(true, true))
  assert(love.filesystem.write(config.anti_hard_save_file, "damaged"))
  check("test_anti_load_failure", Game.setHard(true) == false and Game.state() == G
    and not G.garden.hard and Save.readMode().anti and not Save.readMode().hard)
  assert(Save.erase(true, true))

  for _, hard in ipairs({ false, true }) do
    assert(Save.erase(hard, true))
    G = Game.init(brain, hard, true)
    love.math.setRandomSeed(17)
    local rolled = Game.rollQuest()
    local q, chain = G.garden.quest, G.questChain
    local replay = rolled and Quest.verify(brain, G.garden, chain)
    local before = #G.garden.discovered
    check("test_anti_quest_isolated", before == config.start_count and next(G.garden.recipes) == nil
      and (not hard or #G.garden.recent == config.start_count))
    for _, step in ipairs(chain or {}) do
      replay = replay and Game.usable(step[1]) and Game.usable(step[2])
      local result = Game.combineIds(step[1], step[2])
      replay = replay and result == step[3]
    end
    check("test_anti_quest", replay and q.done and q.crosses == q.par and G.garden.questsDone == 1)
    local newest = G.items[#G.items].id
    local usableCount = 0
    for _, id in ipairs(G.garden.discovered) do if Game.usable(id) then usableCount = usableCount + 1 end end
    check("test_anti_hard", not hard or (G.garden.recent[#G.garden.recent] == newest
      and usableCount == #G.garden.recent and usableCount <= config.hard.window))

    -- Cache every pair except one whose ordinary anti result is already known.
    assert(Save.erase(hard, true))
    G = Game.init(brain, hard, true)
    local knownResult = Game.combineIds(1, 2)
    local last = Brain.key(1, 2)
    for i, a in ipairs(G.garden.discovered) do
      for j = i, #G.garden.discovered do G.garden.recipes[Brain.key(a, G.garden.discovered[j])] = knownResult end
    end
    G.garden.recipes[last] = nil
    assert(Game.save())
    G = Game.init(brain, hard, true)
    local function known(w) return G.garden.known[w] end
    local want = brute(brain, 1, 2, known)
    local verified = Quest.verify(brain, G.garden, { { 1, 2, want } })
    local lastPair = G.untried == 1
    local got = Game.combineIds(1, 2)
    local untried = G.untried
    check("test_anti_last_pair", verified and lastPair and got == want and got ~= knownResult
      and untried > 1 and Game.combineIds(2, 1) == got and G.untried == untried)
  end

  for _, mode in ipairs(modes) do assert(Save.erase(mode[1], mode[2])) end
  assert(Storage.erase(config.mode_file))
  assert(love.filesystem.write(config.mode_file, "hard\n"))
  local legacy = assert(Save.readMode())
  check("test_anti_legacy_mode", legacy.hard and not legacy.anti)
  assert(Save.writeMode(false))
end

return Test
