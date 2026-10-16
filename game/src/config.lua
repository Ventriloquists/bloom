-- Tunables and asset paths (no user-facing text here; see strings/).
return {
  language        = "en",
  identity        = "bloomcraft",
  test_identity   = "bloomcraft-selftest",
  save_file       = "garden.sav",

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
  rarity = {
    { key = "common",    min_zipf = 3.3, color = "cream",  petals = 46, pitch = 1.00 },
    { key = "uncommon",  min_zipf = 2.5, color = "green",  petals = 60, pitch = 1.06 },
    { key = "rare",      min_zipf = 1.9, color = "sky",    petals = 80, pitch = 1.12 },
    { key = "mythic",    min_zipf = -1,  color = "violet", petals = 110, pitch = 1.19 },
  },

  -- Discovery counts that trigger a milestone celebration (plus "every bloom").
  milestones = { 10, 25, 50, 100, 250, 500, 1000, 2500, 5000, 10000, 20000 },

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
