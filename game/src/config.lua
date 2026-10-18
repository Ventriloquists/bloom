-- Tunables and asset paths (no user-facing text here; see strings/).
return {
  language        = "en",
  identity        = "bloomcraft",
  test_identity   = "bloomcraft-selftest",
  save_file       = "garden.sav",
  hard_save_file  = "garden-hard.sav",
  mode_file       = "mode.sav",

  -- Hard mode: only the `window` most recently grown blooms can be crossed. Growing a bloom
  -- (new or already known) moves it to the front; the oldest one wilts out of the window.
  hard = { window = 12 },

  -- The first `start_count` lines of data/words.txt are the starting seeds.
  start_count     = 5,

  -- Combination score for each candidate word w:
  --   cos(w, normalize(a + b)) - hub_penalty * hubness(w)
  --   - variant_penalty * (w is a trivial variant of a or b, e.g. Wave + Smoke -> Waves)
  --   + novelty_bonus * (neither w nor its inflection root is discovered)
  hub_penalty     = 0.4,
  novelty_bonus   = 0.05,
  variant_penalty = 0.15,
  neighbor_count  = 3,

  -- Rarity tiers by wordfreq Zipf frequency (first match wins). `key` selects strings/ text,
  -- `color` a theme colour; rarer blooms get bigger celebrations.
  -- `nectar` is what a new bloom of that tier earns when pollen drift grows it.
  rarity = {
    { key = "common",    min_zipf = 3.3, color = "cream",  petals = 46, pitch = 1.00, nectar = 3 },
    { key = "uncommon",  min_zipf = 2.5, color = "green",  petals = 60, pitch = 1.06, nectar = 5 },
    { key = "rare",      min_zipf = 1.9, color = "sky",    petals = 80, pitch = 1.12, nectar = 10 },
    { key = "mythic",    min_zipf = -1,  color = "violet", petals = 110, pitch = 1.19, nectar = 25 },
  },

  -- Pollen drift (normal mode only, from `unlock` discoveries): blooms in the garden ripen over
  -- `ripen_time` seconds (times `speed_factor` per bought speed level). Two ripe blooms whose
  -- chips are at most `reach` apart and whose pair is untried cross by themselves; the parents
  -- stay and the result is planted beside them while the garden holds fewer than `max_items`.
  -- Each drift earns nectar (rarity `nectar` for a new bloom, `nectar_known` otherwise), spent on
  -- upgrades (`<name>_costs`, one entry per level) or a quest hint (`hint_cost`):
  --   speed:   each level multiplies ripening time by `speed_factor`
  --   spread:  each level lets a ripe bloom pollinate one more ripe neighbour at once
  --   yield:   each level adds 1 nectar to every drift
  --   chain:   blooms grown by drift are born ripe, so finds can set off chain reactions
  --   shuffle: once the garden has stalled for `shuffle_delay` seconds (every chip ripe, no
  --            untried pair in reach), the chips swap places at random
  idle = {
    unlock       = 50,
    ripen_time   = 24,
    speed_factor = 0.8,
    speed_costs  = { 10, 25, 50, 100, 200 },
    spread_costs = { 15, 40, 100 },
    yield_costs  = { 20, 50, 120, 300, 750 },
    chain_costs  = { 500 },
    shuffle_costs = { 300 },
    shuffle_delay = 3,
    reach        = 64,
    drift_time   = 1.2,
    max_items    = 24,
    nectar_known = 1,
    hint_cost    = 15,
  },

  -- Discovery counts that trigger a milestone celebration (plus "every bloom").
  milestones = { 10, 25, 50, 100, 250, 500, 1000, 2500, 5000, 10000, 20000 },

  -- Quests: grow a randomly chosen target. A hidden random walk of up to `walk_crosses` crosses
  -- from the current garden (`fresh_bias` = chance to build on a word the walk just found)
  -- proposes targets, stopping early once `enough` preferred targets turn up; the target's own
  -- recipe chain (its par) is then replayed to prove it is reachable.
  -- Targets with par in min_par..max_par, rarity tier <= max_tier, at least `min_letters`
  -- letters, and a base word form (not an inflection) from an undiscovered family are
  -- preferred. At most `verify_tries` chains are replayed per roll.
  quest = {
    walk_crosses = 18,
    enough       = 2,
    fresh_bias   = 0.7,
    min_par      = 2,
    max_par      = 5,
    max_tier     = 2,
    min_letters  = 4,
    verify_tries = 6,
    -- Warmth = similarity of the closest discovered bloom to the target, rescaled from
    -- floor..ceiling to 0..1 (random words sit around 0.28, close kin around 0.85).
    warmth_floor   = 0.30,
    warmth_ceiling = 0.85,
    -- Warmth levels (last level whose `min` is reached wins); `key` selects strings/ text.
    warmth = {
      { key = "cold",      min = 0,    color = "sky" },
      { key = "cool",      min = 0.25, color = "green" },
      { key = "warm",      min = 0.5,  color = "yellow" },
      { key = "hot",       min = 0.75, color = "orange" },
      { key = "scorching", min = 0.95, color = "pink" },
    },
  },

  -- Below the reference window size the whole UI is drawn smaller (in `scale_step` steps,
  -- never below `min_scale`), so small windows keep the full desktop layout.
  ui = { ref_width = 1280, ref_height = 800, min_scale = 0.6, scale_step = 0.05 },

  fonts = {
    display = "assets/fonts/ArchivoBlack-Regular.ttf",
    body    = "assets/fonts/SpaceMono-Bold.ttf",
  },

  data = {
    words   = "data/words.txt",
    vectors = "data/vectors.bin",
    hub     = "data/hub.bin",
    style   = "data/style.bin",
    freq    = "data/freq.bin",
    family  = "data/family.bin",
    meta    = "data.meta",
    recipes = "data/recipes.txt",
  },
}
