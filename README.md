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

## How combining works

1. `tools/build_embeddings.py` extracts candidates from the **local model's tokenizer**, not
   `tools/words.txt`. It keeps word-start tokens that decode to ASCII English letters, rejects
   special/continuation tokens, punctuation, numbers and words shorter than 3 letters, then
   checks membership in wordfreq's English frequency data. Rare words are kept: any positive
   frequency qualifies, with **no maximum word length or candidate-count cap**. The five
   starting seeds must also pass these filters. Candidates are sorted for reproducible IDs,
   embedded with Qwen3-Embedding (last-token pooling, Matryoshka-truncated to 256 dims), and
   exported to `game/data/`. The current export contains 26,018 terms.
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
not during play, and the resulting vocabulary is finite. Word-start tokens plus frequency-list
membership are a heuristic, not a guarantee of dictionary-quality concepts: names, slang,
abbreviations and oddities can remain (part of the fun), while multi-token words and phrases
are absent. No optional semantic quality gate is applied, to avoid filtering out rare concepts.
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
- 50 ms budgets for scoring and kin lookup

Python tests cover the filtering pipeline, the PCA rotation (dot products preserved, idempotent)
and verify the export against the local tokenizer.

Fonts: Archivo Black and Space Mono (SIL Open Font License, see `game/assets/fonts/`).
