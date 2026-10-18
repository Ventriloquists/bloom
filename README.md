# Bloomcraft

An Infinite-Craft-style crafting game built with [LÖVE](https://love2d.org), where combinations
grow from locally precomputed **Qwen3-Embedding-0.6B** vectors. Playing needs no model download,
Python installation, account, or inference server. There are 20,032 possible blooms.

## Play

```sh
./love.app/Contents/MacOS/love game
```

Drag seeds from the **Seed Vault** (right) into the garden and drop one bloom onto another to
cross-pollinate. Click a vault chip to plant it, double-click to clone, right-click (or drag back
to the vault) to discard, and just start typing to search (prefix matches come first; **Enter**
plants the top match). Progress saves automatically.

First launch opens a short guide. **HELP / F1** reopens it, with sound, fullscreen, and
**reduced motion** controls. Reduced motion removes screen shake, particles, animated flower
rotation, flashing, and sliding discovery banners without changing crafting rules.
Menu buttons support **Tab / Shift+Tab / arrows**, then **Enter / Space**. **Escape** cancels
a drag without discarding the original bloom, clears search, or dismisses a dialog.
The main toolbar wraps at smaller window sizes (minimum 960 x 600). Below 1280 x 800 the whole
UI is drawn smaller (down to 60%, see `config.ui`) so small windows keep the full layout.

**CLEAR** removes only loose blooms; discoveries and recipes stay in the vault. **RESET**
opens a cancel-first confirmation showing which garden and how much progress will be reset.
The other mode and accessibility preferences are preserved. A failed reset write does not
replace the active garden.

- **Rarity:** every term has a tier from its real-world word frequency: common, uncommon, rare
  or mythic. The tier shows as a gem on the chip, a sticker on the discovery banner, and a
  bigger burst, shockwave and screen shake for rarer finds.
- **Milestones:** reaching 10, 25, 50, 100, 250… blooms triggers a fanfare banner. The vault
  progress bar tracks the next milestone.
- **Tooltips:** hover a bloom to see its rarity, its first recipe, its generation (crosses away
  from the starting seeds), how many recipes use it, and its closest kin.
- Re-growing a known bloom flashes its vault chip and shows an "already bloomed" note.

### Quests

The quest card (top right of the garden; in narrow windows it may overlap the title rather than
take more of the garden) names a randomly chosen bloom to grow. Its corner **–** button
minimizes it to a single row (target and warmth); click the minimized card to expand it again.
The choice is remembered.

- **Fair targets:** a hidden random walk of crosses from your current garden proposes candidates,
  preferring common/uncommon base words (no inflections) of 4+ letters. The candidate's own
  recipe chain is then replayed alone to prove it can be grown from the garden as it was when
  the quest began. The chain length is the quest's **par**.
- **Warmth:** the bar shows how close your nearest bloom is to the target in embedding space
  (cold → cool → warm → hot → scorching), and the card names that closest bloom. A discovery
  that beats it pops a "WARMER!" note.
- Only new (untried) crosses count against par; replaying known recipes is free. Growing the
  target plays a fanfare banner and turns the card green. **NEXT QUEST** starts another.
  **SKIP** swaps in a different target (it keeps the current one if no other is reachable). A
  chip lying over the card's button takes the click instead.
- The quest, its cross count and the number of completed quests are saved. RESET clears them.
  If no target is reachable (e.g. every cross is known), the card says so and retries after
  your next new cross. Walk length, par range and warmth scale live in `config.quest`.

### Hard mode

Press **HARD** (next to RESET) to switch to a separate hard-mode garden; press it again to go
back. Each mode has its own save, and the game reopens in the mode you played last.

- Only your **12 most recently grown blooms** can be crossed (`config.hard.window`). Growing a
  bloom (new *or* already known) makes it the newest; the oldest then **wilts**. The starting
  seeds get no special treatment.
- Wilted blooms stay in the vault (dimmed, below the usable ones) and keep their recipes, but
  can't be planted or crossed. To use one again, re-grow it from a known recipe.
- In NEWEST order the usable blooms follow the window, and the oldest one is marked **WILTS
  NEXT**.
- The footer counts untried pairs **within the window**. The last-pair rescue still applies
  there. If no untried pair is left in the window, the footer says **STUCK**: replay a recipe
  that grows a wilted bloom, or RESET.
- Quests only propose targets whose recipe chain can be grown from the window as it slides,
  and warmth only considers usable blooms.

### Pollen drift (idle)

Pollen drift unlocks at **50 discovered blooms**, in normal mode only. Until then, a small
panel under the title shows how many blooms are still needed. Reaching 50 plays an
"UNLOCKED" banner, and older saves already past 50 show it once on load.

- **Ripening:** every chip in the garden ripens over 24 seconds. A ring around its flower fills
  green and turns into a glowing orange ring once ripe. Dragged, merging and drifting chips
  don't ripen. Ripening also pauses while a dialog is open.
- **Drift:** a ripe chip pairs with the closest ripe chip within reach (64 px between chip
  edges) if that pair is **untried**. Pollen arcs between them, and they cross by themselves.
  - Both parents **stay** and start ripening again.
  - A new bloom is planted beside them, so clusters keep growing. This stops once the garden
    holds 24 chips; after that, new blooms only go to the vault.
  - Tried pairs never drift, so a settled garden stops until you plant or rearrange blooms.
  - While you drag a bloom, orange dots show which chips its pollen would reach.
- **Crosses:** drifts spend untried pairs like normal crosses (including the last-pair rescue).
  They never count against quest par, but a drift can still complete a quest. The discovery
  banner says "pollen drift".
- **Nectar:** each drift earns nectar. A new bloom earns 3 / 5 / 10 / 25 by rarity, and a
  known result earns 1. Before unlocking, a note under the title shows how many blooms are
  still needed.
- **Upgrade shop:** once unlocked, a honeycomb tab on the vault's left edge shows your nectar
  (12.3k style for big numbers). A pink dot means something is affordable. Clicking the tab
  slides the **UPGRADES** panel over the vault, and clicking it again (or Escape) closes it.
  Typing a search also closes it, so you can see the vault. Whether it's open is remembered.
  - The top of the panel is a big nectar counter, with the nectar earned in the last minute.
  - Below it is one row per upgrade: its name, level pips, what it does, its effect now → next,
    and a BUY button (yellow when affordable, green at MAX).

  Upgrades:
  - **FASTER** (10, 25, 50, 100, 200): each level cuts ripening time by 20%.
  - **SPREAD** (15, 40, 100): each level lets a ripe bloom pollinate one more ripe neighbour at
    once, up to 4. Each drift is its own cross.
  - **NECTAR +1** (20, 50, 120, 300, 750): each level adds 1 nectar to every drift.
  - **CHAIN** (500, once): blooms grown by drift are born ripe, so a find can set off a chain
    reaction.
  - **SHUFFLE** (300, once): after 3 s of stall, the chips swap places at random. A stall is
    when every chip is ripe, no pair within reach is untried, but some pair further apart is.
    A garden whose pairs are all tried is left alone.
- **HINT** (15 nectar, on the quest card): names the next cross of the quest's recipe chain.
  The hint stays until you grow that cross. If a cross tried since the quest began now grows
  something else, the trail has gone cold: you get no hint and pay nothing.
- Nectar, upgrade levels, each chip's ripeness, the hint and the quest's chain are saved.
  RESET clears them. Tunables live in `config.idle`, and nectar per rarity in `config.rarity`.

## How combining works

1. `tools/build_embeddings.py` extracts candidates from the **local model's tokenizer**, not
   `tools/words.txt`. It keeps word-start tokens that decode to ASCII English letters, rejects
   special/continuation tokens, punctuation, numbers and words shorter than 3 letters. Each
   word must then appear in the **English dictionary** `tools/english_words.txt` and in
   wordfreq's English frequency data. wordfreq alone lets through foreign words (Bereich,
   Gracias) and code fragments (Confl, Escap); the dictionary removes them. Rare words are
   kept: any positive frequency qualifies, with **no maximum word length or candidate-count
   cap**. The five starting seeds must also pass these filters. Candidates are sorted for
   reproducible IDs, embedded with Qwen3-Embedding (last-token pooling, Matryoshka-truncated
   to 256 dims), and exported to `game/data/`. The current export contains 20,032 terms.
2. In game, `A + B` → the element `w` that maximises

   ```
   cos(w, A + B) − hub_penalty·hub(w) + novelty_bonus·[w's word family undiscovered]
                 − variant_penalty·[w is an inflection of A or B]
   ```

   The hubness penalty stops generic words from dominating. The variant penalty stops trivial
   results like Wave + Smoke = Waves (before it, 44% of random crosses returned an inflection
   of an input). Word families (`family.bin`: plurals, -ing, -ed and -ly forms) also keep the
   novelty bonus from rewarding mere inflections. Results are cached per save, so a recipe
   always yields the same thing once found.
3. `game/data/recipes.txt` pins a few classic opening crosses (e.g. Water + Fire = Steam).
   Only terms present in the extracted vocabulary can be pinned. Sprout is not a qualifying
   single tokenizer token, so Seed + Earth now uses embedding scoring instead.
4. Each element's flower icon comes from the top 3 principal components of its embedding, so
   related concepts bloom in related colours and shapes. Icons are rendered once into a shared
   texture atlas.

### Running out of combinations

The vault footer counts **untried unordered pairs of discovered terms**, including self-pairs.
With `n` discovered terms there are `n * (n + 1) / 2` possible pairs; cached recipes count only
once, regardless of input order. Repeating a recipe never spends another pair.

- At **exactly one** untried pair, a persistent warning appears.
- Trying that last pair selects the highest-scoring **undiscovered** term if any remain.
  This overrides a pinned recipe only if its normal result is already known. Discovering
  another term immediately opens new pairs. Previously cached recipes never change.
- With **zero** untried pairs, the footer explicitly shows **GAME OVER**, including for older
  saves already stuck with undiscovered terms. Known recipes and RESET remain available.
- Discovering every available term shows a completion message while remaining pairs can
  still be explored. Counts and warnings are reconstructed from saved discoveries/recipes.

Qwen3-Embedding is **not a text-generating model**. Extraction happens when rebuilding data,
not during play, and the resulting vocabulary is finite. Multi-token words and phrases are
absent.

The dictionary is generated by `tools/build_dictionary.py` from
[SCOWL](http://wordlist.aspell.net/) 2020.12.07 (size 70, US/UK/Canadian/Australian
spellings). It keeps common words, inflections and proper nouns such as places, people,
months and nationalities. It excludes abbreviations, contractions, hacker jargon and acronyms
(entries with consecutive capitals, such as MHz or CNN). The SCOWL license notice is in
`tools/SCOWL-Copyright.txt`.
### Fast exact search

The exported vectors are rotated into their PCA basis. Rotation preserves dot products, so
scores are unchanged, but most of the variance moves into the first dimensions. The search
scores each candidate on the first 24 / 64 / 128 dimensions and bounds the rest with
Cauchy–Schwarz (precomputed tail norms). A candidate is dropped once its upper bound can't
beat the best score so far.

The result is **exactly** the brute-force argmax, which the self-test verifies. It does about
a quarter of the multiply-adds. On the tested machine, an uncached combination dropped from
~34 ms to ~10 ms and the close-kin lookup from ~45 ms to ~10 ms, with LuaJIT's JIT
unavailable on arm64. Cached combinations skip scoring.

## Text & data

All user-facing text lives in `game/strings/en.lua` (add a language by copying it and setting
`language` in `game/src/config.lua`). Element names live in `game/data/words.txt`.

## Rebuild the data

```sh
uv venv --python 3.12 tools/.venv
uv pip install --python tools/.venv/bin/python -r tools/requirements.txt
tools/.venv/bin/python -m tools.build_dictionary   # optional: regenerate english_words.txt
tools/.venv/bin/python -m tools.build_embeddings
tools/.venv/bin/python -m tools.build_embeddings --reuse   # re-export only, no model needed
```

`--reuse` re-runs the export (PCA rotation, hub/style/frequency/family files) from the existing
`words.txt` + `vectors.bin`. It is idempotent.

The model is loaded locally; gameplay needs no Python server or network access. Rebuilds can
change the available terms. Saves use names, retaining matching discoveries and recipes;
terms no longer in the vocabulary (and recipes involving them) are omitted on load.

## Test

```sh
./love.app/Contents/MacOS/love game --selftest   # logic, save/load, drag & drop, string coverage
./love.app/Contents/MacOS/love game --shot       # renders a demo scene to the test save dir
tools/.venv/bin/python -m unittest discover -s tools -p 'test_*.py' -v
```

The game tests cover:
- exact 2/1/0-pair boundaries, self-pairs, rescue, recipe stability and completion
- exhausted saves, reload/reset and drag-and-drop
- pruned search versus brute force for combinations and close kin
- variant and inflection handling
- rarity strings, milestones, tooltip stats, Enter-to-plant and the icon atlas
- quests: target reachability by replaying its chain, warmth, par/cross counting, completion,
  save/load, skip/next, reset and the no-quest state
- hard mode: the sliding window, reviving wilted blooms, vault order, refusing wilted
  blooms (vault, Enter and drag & drop), window pair counts, rescue/stuck states,
  window-aware quests, and separate saves with mode switching
- pollen drift: lock/unlock, ripening, drifting only between ripe neighbours with untried pairs,
  nectar, planting beside the parents, par untouched, mid-flight cancellation, every upgrade
  (speed, spread, nectar +1, chain, shuffle), the upgrade shop (tab, covering the vault, Escape,
  typing, remembered), hints (including a cold trail), save/load (also of
  older saves), no drift in hard mode, reset, and layout at both
  release window sizes
- 50 ms budgets for scoring and kin lookup, 250 ms for choosing a quest

Python tests cover the filtering pipeline, dictionary generation and the PCA rotation (dot
products preserved, idempotent), and verify the export against the local tokenizer and the
English dictionary.

Fonts: Archivo Black and Space Mono (SIL Open Font License, see `game/assets/fonts/`).

## Release candidates

The build script produces local files only. It never uploads or publishes a release.

### Downloadable desktop build

```sh
python3 tools/package_game.py
# dist/Bloomcraft.love -- open with LOVE 11.4+ on macOS, Windows or Linux

python3 tools/package_game.py --mac-app love.app
# also produces dist/Bloomcraft-macOS.zip, including the local LOVE runtime
```

The macOS bundle runs without a separate LOVE install. It is **ad-hoc signed for local
testing**, not Developer ID signed or notarized: public distribution still needs an Apple
signing/notarization pass. The original runtime bundle is never modified. Native Windows
and Linux standalone bundles are not generated; use the portable `.love` with LOVE installed.

The `.love` archive uses deterministic ordering/timestamps and contains only runtime source,
data, fonts, tests, and notices, not model weights, tools, saves, or workstation metadata.
Each output has a `.sha256` file. The macOS ZIP is not byte-reproducible because signing and
bundle metadata are platform-dependent.

### Experimental browser build

```sh
npm ci
npm run build:web
python3 -m http.server 8765 --bind 127.0.0.1 --directory dist/web
# visit http://127.0.0.1:8765/
```

`dist/Bloomcraft-web.zip` contains a complete static site with `index.html` at its root.
Serve over HTTP(S), not `file://`. It uses love.js compatibility mode, so cross-origin
isolation headers are not required. Click **LET'S GROW** to load the runtime. A desktop
browser with WebAssembly/WebGL, keyboard and mouse is recommended; mobile is not a
supported release target. Initial memory is 512 MiB and the download is roughly 25 MB.
The browser runtime is LOVE 11.5, matching the native runtime used here. npm's newest
`love.js` release (11.4.1) predates LOVE 11.5, so `package.json` pins
[Davidobot/love.js](https://github.com/Davidobot/love.js) master at a reviewed commit; its
compiler is identical to 11.4.1 and only the prebuilt runtime differs. Because npm skips
integrity checks for git dependencies, the build verifies the runtime's SHA-256 and refuses
any other runtime. [2dengine/love.js](https://github.com/2dengine/love.js) is a
more actively maintained 11.5 player. It is not used because it replaces the standard
Emscripten loader with hand-maintained glue and stores saves in a different IndexedDB
location (existing browser saves would not carry over). It also continues with an empty
save folder if storage fails to load, and it caches packages without versioning.

Browser saves are separate from desktop saves and scoped to the site's origin. The wrapper
syncs to IndexedDB every two seconds and when the page is hidden, with a visible status and
retry on storage failure. Clearing site data/private browsing can erase progress. A forced
tab kill may lose the last unsynced changes. The pinned runtime has a small, checked build-time
adaptation exposing its filesystem sync function; upstream only syncs on `beforeunload`.

The browser compiler has an upstream `uuid` advisory reported by `npm audit` (build-time
dependency, not shipped as a browser Node module). Its UUID v4 call does not use the affected
v3/v5/v6 buffer APIs, but upgrading the runtime/toolchain remains a pre-release maintenance
item. Browser audio/performance and persistence need testing across the browsers you support;
this is an experimental candidate, not a claim of full desktop parity.

### Save safety and recovery

Garden, mode, and accessibility files have checksummed writes. Before replacing a valid
file, the game keeps and verifies its previous copy as `.bak`. A damaged primary garden
loads from that backup with a notice. If neither copy is readable, loading fails explicitly
rather than silently replacing progress with a fresh garden. Old version-1 saves still load.

Write failures stay visible and retry every five seconds. Mode switching is blocked when
the current garden cannot be saved, and quitting prompts before discarding unsaved changes.
In-flight combinations finish before saving; focus loss also saves. Saves remain name-based,
so vocabulary rebuilds retain matching discoveries.

Save folders when running from source or opening the portable `.love` with LOVE:

- macOS: `~/Library/Application Support/LOVE/bloomcraft/`
- Windows: `%APPDATA%\LOVE\bloomcraft\`
- Linux: `~/.local/share/love/bloomcraft/`

Normal/hard progress is in `garden.sav` / `garden-hard.sav`; preferences are in `settings.sav`.
LOVE uses a different location for a bundled macOS application:
`~/Library/Application Support/bloomcraft/` (without the `LOVE/` parent). To move your
existing source/portable garden to the bundled app, close both games and copy the contents
of the old save folder into the bundled app's save folder. Back up both folders first.
Back up the whole folder before manual recovery. With the game closed, copy a verified `.bak`
over its matching primary file. Do not edit checksummed files directly. Tests and screenshots
use the separate `bloomcraft-selftest` identity.

### Release verification and remaining gates

```sh
python3 -m unittest tools.test_package_game -v
./love.app/Contents/MacOS/love dist/Bloomcraft.love --selftest
```

The release regressions additionally cover modal input isolation, safe reset/cancel,
settings persistence, failed writes/retries, corrupted-save recovery, pending merges, bounded
search, drag cancellation, UI scaling, quest card placement and minimizing, and toolbar/help
layout at 960 x 600 and 1360 x 840. They render
`release-*.png` screenshots to the test save directory for visual inspection.
The browser candidate was also manually verified for drag-and-drop crafting, IndexedDB
sync, reload followed by planting a restored discovery, and a visible storage-failure/retry
state. This does not replace testing on all advertised browsers.

Before a public launch:

- Review the full vocabulary for the intended audience and age rating; it is dictionary-
  filtered, not a curated all-ages content list.
- Review third-party data licensing, especially wordfreq's guidance on transformed data.
  Packaged credits describe the derived frequency data and include upstream attribution.
  No new license is assigned to the game's original code by this publishing pass.
- Sign/notarize the macOS build and playtest the platforms/browsers you intend to advertise.
- Prepare original store artwork, an application icon, and platform-specific release metadata.
- See `game/credits.txt` and the packaged `licenses/` folder for sources and notices.
