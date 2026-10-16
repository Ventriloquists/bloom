# Bloomcraft

An Infinite-Craft-style crafting game built with [LÖVE](https://love2d.org) (`love.app`), where every
combination is grown by the **Qwen3-Embedding-0.6B** model in this folder.

## Play

```sh
./love.app/Contents/MacOS/love game
```

Drag seeds from the **Seed Vault** (right) into the garden and drop one bloom onto another to
cross-pollinate. Click a vault chip to plant it, double-click to clone, right-click (or drag back
to the vault) to discard, and just start typing to search (prefix matches come first; **Enter**
plants the top match). Progress saves automatically.

- **Rarity:** every term has a tier from its real-world word frequency: common, uncommon, rare
  or mythic. The tier shows as a gem on the chip, a sticker on the discovery banner, and a
  bigger burst, shockwave and screen shake for rarer finds.
- **Milestones:** reaching 10, 25, 50, 100, 250… blooms triggers a fanfare banner. The vault
  progress bar tracks the next milestone.
- **Tooltips:** hover a bloom to see its rarity, its first recipe, its generation (crosses away
  from the starting seeds), how many recipes use it, and its closest kin.
- Re-growing a known bloom flashes its vault chip and shows an "already bloomed" note.

### Quests

The quest card (top right of the garden, or under the title in narrow windows) names a randomly
chosen bloom to grow.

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
- 50 ms budgets for scoring and kin lookup, 250 ms for choosing a quest

Python tests cover the filtering pipeline, dictionary generation and the PCA rotation (dot
products preserved, idempotent), and verify the export against the local tokenizer and the
English dictionary.

Fonts: Archivo Black and Space Mono (SIL Open Font License, see `game/assets/fonts/`).
