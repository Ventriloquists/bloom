# Bloomcraft

An Infinite-Craft-style crafting game built with [LÖVE](https://love2d.org), where combinations
grow from locally precomputed **Qwen3-Embedding-0.6B** vectors. Playing needs no model download,
Python installation, account, or inference server. There are 19,999 possible blooms.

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
The other gardens and accessibility preferences are preserved. A failed reset write does not
replace the active garden.

- **Rarity:** every term has a tier from its real-world word frequency: common, uncommon, rare
  or mythic. The tier shows as a gem on the chip, a sticker on the discovery banner, and a
  bigger burst, shockwave and screen shake for rarer finds.
- **Milestones:** reaching 10, 25, 50, 100, 250… blooms triggers a fanfare banner. The vault
  progress bar tracks the next milestone.
- **Tooltips:** hover a bloom to see its rarity, its first recipe, its generation (crosses away
  from the starting seeds), how many recipes use it, and its closest kin.
- Re-growing a known bloom flashes its vault chip and shows an "already bloomed" note.
- **NEW:** words, including starting seeds, keep their label until used as an ingredient in
  a completed combination (including a self-cross). Hovering, planting, cloning, and reloading
  do not remove it.
- **Golden tiles:** combine a word with **10 distinct other words** to give its tile a lightly
  golden, shiny finish, both in the vault and in the garden. Repeating a
  pair or combining a word with itself does not add another partner. This progress comes from
  each garden's saved recipes, including existing saves; reduced motion keeps the shine static.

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
  that beats it pops a "WARMER!" note. In ANTI, the direction reverses: the furthest usable
  bloom guides you, and greater distance means warmer.
- Only new (untried) crosses count against par; replaying known recipes is free. Growing the
  target plays a fanfare banner and turns the card green. **NEXT QUEST** starts another.
  **SKIP** swaps in a different target (it keeps the current one if no other is reachable). A
  chip lying over the card's button takes the click instead.
- The quest, its cross count and the number of completed quests are saved. RESET clears them.
  If no target is reachable (e.g. every cross is known), the card says so and retries after
  your next new cross. Walk length, par range and warmth scale live in `config.quest`.

### Hard mode

Press **NORMAL** (next to RESET) to switch to **HARD**; press **HARD** to go back.
This preserves the ANTI toggle. Each combination of toggles has its own save, and the
game reopens in the mode you played last.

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

### Anti-Bloomcraft

Press **ANTI OFF** to turn **ANTI ON**: instead of growing towards the blend of two blooms,
grow as far away from it as possible. Toggle it again to return. ANTI works with either NORMAL
or HARD, giving four independent gardens without changing any existing recipes or progress.

- **Exact inversion:** for normalized blend `q = normalize(A + B)`, choose the eligible word
  maximizing `dot(w, -q)` (equivalently minimizing cosine similarity to the blend). Inputs are
  excluded, self-crosses work, and input order does not matter. There are no pinned recipes,
  hubness penalties, novelty bonuses, or inflection penalties in ANTI.
- **Distance, not antonyms:** expect unexpected semantic detours, not dictionary opposites.
  Different pairs can converge on the same distant bloom. Recipes are cached in that garden.
  Exact score ties choose the lowest vocabulary ID; a zero blend uses that same tie rule.
- **Keep exploring:** the last untried pair picks the furthest *undiscovered* bloom if any remain.
  Cached recipes never change, even when replayed for a quest or to revive a wilted bloom.
- **Quests:** targets and their verified recipe chains use inversion, including last-pair
  rescue and the sliding window in ANTI + HARD. Guidance names the **furthest** usable bloom.
  Warmth uses normalized cosine distance `(1 - similarity) / 2`: identical is cold,
  orthogonal is halfway, opposite is scorching. A new distance record says **FURTHER! WARMER!**.
  This is an inversion hint, not a guarantee of the next cross. Only growing the named target
  completes the quest; completed cards stay fully warm, including after reloading.
- **Mode cues:** the title and subtitle change to ANTI-BLOOMCRAFT, the ANTI button turns dark,
  and RESET names exactly which garden it will reset. Accessibility preferences remain shared.

## How combining works

1. `tools/build_embeddings.py` extracts candidates from the **local model's tokenizer**, not
   `tools/words.txt`. It keeps word-start tokens that decode to ASCII English letters, rejects
   special/continuation tokens, punctuation, numbers and words shorter than 3 letters. Each
   word must then appear in the **English dictionary** `tools/english_words.txt` and in
   wordfreq's English frequency data. wordfreq alone lets through foreign words (Bereich,
   Gracias) and code fragments (Confl, Escap); the dictionary removes them. French-, German-
   and Spanish-dominant entries then pass the reviewed filter below: Feu, Menschen and Bueno
   are excluded, but shared English words and established loanwords remain. Otherwise rare words
   are kept: any positive frequency
   qualifies, with **no maximum word length or candidate-count cap**. The five starting seeds
   must also pass these filters. Candidates are sorted for
   reproducible IDs, embedded with Qwen3-Embedding (last-token pooling, Matryoshka-truncated
   to 256 dims), and exported to `game/data/`. The current export contains 19,999 terms.
2. With ANTI off, `A + B` → the element `w` that maximises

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

### Reviewed foreign-word filtering

English dictionaries can include obscure senses of otherwise foreign words: **feu** has a Scots
land-tenure meaning, but its embedding closely matches French *fire*. A blanket French-word ban
would also remove English words such as air, pain, chef and menu.

The build checks `tools/french_words.txt`, `tools/german_words.txt` and `tools/spanish_words.txt`.
It flags an English-eligible candidate only when it appears in one of these dictionaries,
its English wordfreq Zipf frequency is **below 3.0**, its frequency in that same foreign language
is **at least 3.0**, and that language exceeds English by **at least 1.5**. This is a review heuristic,
not language detection. A word can be flagged by multiple languages; the report shows each match.
`tools/foreign_word_reviews.tsv` records one global **keep/exclude decision and reason** per spelling.
There are 163 reviewed spellings: 130 keeps (including Parfait, Loin, Llama, Leer, Welt and names)
and 33 exclusions. German and Spanish added 95 new reviews and 11 exclusions to the original
French review. Exclusions remain explicit even if frequencies change; keep decisions never
bypass the English dictionary or tokenizer requirements. Any newly flagged, unreviewed candidate
stops a build before embedding or exporting, rather than silently deleting or admitting it.

Sources are pinned by revision and SHA-256 from LibreOffice:
- [French: Grammalecte 7.7](https://github.com/LibreOffice/dictionaries/tree/4f1df64b2e8e14751aa7c2205d170ca016071315/fr_FR/dictionaries), MPL 2.0.
- [German: igerman98/frami, de_DE](https://github.com/LibreOffice/dictionaries/tree/4f1df64b2e8e14751aa7c2205d170ca016071315/de), GPL 2 or 3.
- [Spanish: es_ES](https://github.com/LibreOffice/dictionaries/tree/4f1df64b2e8e14751aa7c2205d170ca016071315/es), GPL 3+, LGPL 3+ or MPL 1.1+.

`tools/build_dictionary.py` with `--french`, `--german` or `--spanish` extracts lowercase ASCII
headwords. German source data is decoded as ISO-8859-1, French and Spanish as UTF-8. Accents are
not stripped and Hunspell inflections are not expanded. Coverage is limited to these headwords
and locales, not every foreign word, inflection or regional variant. Source notices and license
terms are retained in `game/licenses/`. Derived headword lists retain their respective source
licenses and are build-time inputs, not runtime assets. Dictionaries and reviews are checked in,
so ordinary embedding builds and gameplay need no dictionary downloads.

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
tools/.venv/bin/python -m tools.build_dictionary --french   # optional: regenerate French data/notice
tools/.venv/bin/python -m tools.build_dictionary --german   # optional: regenerate German data/notices
tools/.venv/bin/python -m tools.build_dictionary --spanish  # optional: regenerate Spanish data/notices
tools/.venv/bin/python -m tools.build_embeddings --review-foreign   # read-only review report
tools/.venv/bin/python -m tools.build_embeddings
tools/.venv/bin/python -m tools.build_embeddings --reuse   # re-filter/re-export, no model needed
```

`--review-foreign` scans the local tokenizer and prints candidate frequencies, flagging languages and decisions
(`REVIEW` means a decision is missing), without loading model weights or writing game data. Review
each new flag and add a lowercase word, `keep` or `exclude`, and a reason to the tab-separated
review file before building.

`--reuse` applies the same English and reviewed foreign-word filters to the existing `words.txt`,
selects the matching rows of `vectors.bin`, and rebuilds all aligned exports (PCA rotation,
hub/style/frequency/family files and metadata). Repeating it preserves vocabulary and scoring
up to float32 rounding. It can remove words without model inference, but cannot restore a
previously removed word or add new tokenizer candidates; use a full build for those changes.

The model is loaded locally; gameplay needs no Python server or network access. Rebuilds can
change the available terms. Saves use names, retaining matching discoveries and recipes;
terms no longer in the vocabulary (and recipes involving them) are omitted on load. This includes
cached Fire + Fire = Feu recipes, which can then be discovered again under the new vocabulary.
Excluded quest targets and loose blooms are also dropped. This applies to all four gardens;
unaffected discoveries and cached recipes remain.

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
- NEW labels through planting, hover, combinations and reload; distinct-partner counts,
  the 9/10 golden-tile boundary, self-crosses, repeats, resets and separate gardens
- quests: target reachability by replaying its chain, warmth, par/cross counting, completion,
  save/load, skip/next, reset and the no-quest state
- hard mode: the sliding window, reviving wilted blooms, vault order, refusing wilted
  blooms (vault, Enter and drag & drop), window pair counts, rescue/stuck states,
  window-aware quests, and separate saves with mode switching
- 50 ms budgets for scoring and kin lookup, 250 ms for choosing a quest

Python tests cover the filtering pipeline, exact foreign-frequency thresholds, reviewed keeps
and exclusions, unknown-review failures, dictionary source checksums, reuse row alignment and
the PCA rotation (dot products preserved, idempotent). They verify all aligned exports against
the local tokenizer and dictionaries. Game tests cover Fire self-crosses and migration of
excluded words, recipes and quests in all four gardens.

Fonts: Archivo Black and Space Mono (SIL Open Font License, see `game/assets/fonts/`).

## Release candidates

The build script produces local files only. It never uploads or publishes a release.
The GitHub Actions workflow below publishes the browser build and downloadable snapshots.

### Downloadable desktop build

```sh
python3 tools/package_game.py
# dist/Bloomcraft.love -- open with LOVE 11.4+ on macOS, Windows or Linux

python3 tools/package_game.py --mac-app love.app
# also produces dist/Bloomcraft-macOS.zip, including the local LOVE runtime

python3 tools/package_game.py --win64 love-11.5-win64
# also produces dist/Bloomcraft-Windows-x86_64.zip from the extracted official runtime

bash tools/package_linux.sh
# on Ubuntu 24.04 with love, patchelf and wrappe: builds the host's single-file executable
```

The macOS bundle runs without a separate LOVE install. It is **ad-hoc signed for local
testing**, not Developer ID signed or notarized: public distribution still needs an Apple
signing/notarization pass. The original runtime bundle is never modified.

Snapshot desktop downloads are single executables packed with
[wrappe](https://github.com/Systemcluster/wrappe), not the intermediate ZIPs above.
On Windows, run `Bloomcraft-Windows-x86_64.exe`. On macOS or Linux, give the downloaded
file execute permission (for example `chmod +x Bloomcraft-Linux-arm64`) and run it.
The first launch extracts the bundled engine and game into `Bloomcraft-runtime` in your
temporary directory. Each build has its own cache, so running an older snapshot cannot
overwrite a newer runtime. With all instances closed, you can delete this directory to
reclaim space without removing saved gardens; the next launch extracts the runtime again.
The Linux builds target Ubuntu 24.04 and require a compatible system glibc and graphics stack.

The `.love` archive uses deterministic ordering/timestamps and contains only runtime source,
data, fonts, tests, and notices, not model weights, tools, saves, or workstation metadata.
Each Python packager output has a `.sha256` file. The macOS ZIP is not byte-reproducible because signing and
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

The canonical public URL is **https://ventriloquists.ai/bloom/**. The static
[page metadata](tools/web/index.html) includes Open Graph, a Twitter large-image card,
and VideoGame structured data; [the sitemap](tools/web/sitemap.xml) uses the same URL.
[The social card](tools/web/social-card.png) is a 1200 x 630 PNG, bundled in both the
web directory and ZIP so previews work without JavaScript or the game runtime.
Its editable [SVG source](tools/web/social-card.svg) uses the game's bundled Archivo Black
and Space Mono fonts. To update it, serve the repository root over HTTP, open
`/tools/web/social-card.svg` in a browser, wait for `document.fonts.ready`, and capture the
SVG at 1200 x 630 with device scale 1 to replace the PNG. Only the PNG is shipped.
If the public URL changes, update the canonical, social, structured-data, and sitemap URLs
together. Submit the sitemap to search engines or reference it from the host's root
`robots.txt`; a `robots.txt` under `/bloom/` would not control crawling.

The browser compiler has an upstream `uuid` advisory reported by `npm audit` (build-time
dependency, not shipped as a browser Node module). Its UUID v4 call does not use the affected
v3/v5/v6 buffer APIs, but upgrading the runtime/toolchain remains a pre-release maintenance
item. Browser audio/performance and persistence need testing across the browsers you support;
this is an experimental candidate, not a claim of full desktop parity.

### Automated web publishing and Snapshot releases

[Publish Web](.github/workflows/web.yml) runs on pushes to `main` and can also be started
manually from the Actions tab with `main` selected. It uses
[Systemcluster/actions](https://github.com/Systemcluster/actions) for Node.js setup
(`setup-node-v0`) and branch publishing (`release-branch-v0`).

The workflow installs locked dependencies with `npm ci`, runs the packaging tests, and builds
the browser version. Only the contents of `dist/web` are published to the root of the `web`
branch, which is created if needed. Old generated files are removed on each publish, while
branch history is retained. Publishing uses the built-in `GITHUB_TOKEN` with `contents: write`;
no extra secret is required. Deployments are serialized, and pushes to `web` do not trigger
another build. Static hosting for the `web` branch must be configured separately.

After publishing the branch, `release-github-v0` moves the `snapshot` tag to the built commit
and publishes the rolling [Snapshot pre-release](https://github.com/Ventriloquists/bloom/releases/tag/snapshot)
with `Bloomcraft.love`, `Bloomcraft-web.zip`, and executable bundles for Windows x86-64,
macOS (ARM64 supported), and Ubuntu Linux (amd64 and arm64). The release waits for all
four desktop builds. CI uses checksum-pinned [wrappe v1.0.7](https://github.com/Systemcluster/wrappe/releases/tag/v1.0.7)
binaries for every target.
Each successful run replaces the previous snapshot rather than
creating a versioned release.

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

Normal/hard progress is in `garden.sav` / `garden-hard.sav`; ANTI uses `garden-anti.sav` and
`garden-anti-hard.sav`. The last toggle combination is in `mode.sav`; shared preferences are in
`settings.sav`. Existing normal/hard saves and the legacy hard-mode preference still load.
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
layout at 960 x 600 and 1360 x 840. Anti regressions compare inversion against exhaustive
scoring, cover zero-vector/tie handling, all four save combinations, failed switches, quest
replay and last-pair rescue, and render both Anti layouts at both sizes. They render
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
