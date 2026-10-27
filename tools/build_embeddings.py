"""Embed the element vocabulary with Qwen3-Embedding-0.6B and export it for the LÖVE game.

Usage: tools/.venv/bin/python -m tools.build_embeddings [--reuse | --review-foreign]
  --reuse           re-filter and re-export existing words/vectors without loading the model
  --review-foreign  report French/German/Spanish-dominant candidates without changing data
Outputs (in game/data/):
  words.txt       - one element name per line (index order)
  vectors.bin     - float32 little-endian, N x DIM, L2-normalised, rotated into a PCA basis
  hub.bin         - float32 per word: mean similarity to its K nearest neighbours (hubness penalty)
  style.bin       - float32 N x 3: squashed top principal components (drives flower visuals)
  freq.bin        - float32 per word: wordfreq Zipf frequency (drives rarity tiers)
  family.bin      - int32 per word: 1-based id of its inflection root (Waves -> Wave)
  meta.lua        - element count, vector dimension and basis
"""

import argparse
import csv
import os
import re
import sys

import numpy as np
import torch
import torch.nn.functional as F
from transformers import AutoModel, AutoTokenizer
from wordfreq import zipf_frequency

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODEL_DIR = os.path.join(ROOT, "Qwen3-Embedding-0.6B")
OUT_DIR = os.path.join(ROOT, "game", "data")
DICTIONARY = os.path.join(ROOT, "tools", "english_words.txt")  # from tools/build_dictionary.py
FOREIGN_DICTIONARIES = {
    language: os.path.join(ROOT, "tools", name + "_words.txt")
    for language, name in (("fr", "french"), ("de", "german"), ("es", "spanish"))
}
FOREIGN_REVIEWS = os.path.join(ROOT, "tools", "foreign_word_reviews.tsv")

DIM = int(os.environ.get("DIM", "256"))  # Matryoshka truncation keeps quality, shrinks data
HUB_K = 10
STARTING_SEEDS = ("Water", "Fire", "Earth", "Wind", "Seed")
PROMPT = "Instruct: Given a thing or concept, represent it to find related things and concepts\nQuery: "


def load_dictionary(path=DICTIONARY):
    with open(path, encoding="utf-8") as f:
        return set(f.read().split())


def load_reviews(path=FOREIGN_REVIEWS):
    reviews = {}
    with open(path, encoding="utf-8", newline="") as f:
        rows = csv.DictReader((line for line in f if not line.startswith("#")), delimiter="\t")
        if rows.fieldnames != ["word", "decision", "reason"]:
            raise ValueError(f"Invalid foreign-word review header: {path}")
        for row in rows:
            word = row["word"]
            if (None in row or not re.fullmatch(r"[a-z]{3,}", word or "")
                    or row["decision"] not in {"keep", "exclude"}
                    or not (row["reason"] or "").strip() or word in reviews):
                raise ValueError(f"Invalid or duplicate foreign-word review: {row}")
            reviews[word] = row["decision"]
    return reviews


def english_candidates(words, frequency=zipf_frequency, dictionary=None):
    dictionary = load_dictionary() if dictionary is None else dictionary
    return [
        word for word in words
        if re.fullmatch(r"[A-Za-z]{3,}", word)
        and word.lower() in dictionary and frequency(word.lower(), "en") > 0
    ]


def foreign_candidates(words, frequency=zipf_frequency, foreign_dictionaries=None):
    if foreign_dictionaries is None:
        foreign_dictionaries = {
            language: load_dictionary(path) for language, path in FOREIGN_DICTIONARIES.items()
        }
    flagged = {}
    for word in sorted({word.lower() for word in words}):
        english = frequency(word, "en")
        if english >= 3:
            continue
        matches = {}
        for language, dictionary in foreign_dictionaries.items():
            if word not in dictionary:
                continue
            foreign = frequency(word, language)
            # Zipf values have two decimals; avoid subtraction rounding at the boundary.
            if foreign >= 3 and round(foreign - english, 2) >= 1.5:
                matches[language] = foreign
        if matches:
            flagged[word] = {"en": english, **matches}
    return flagged


def filter_words(words, frequency=zipf_frequency, dictionary=None, foreign_dictionaries=None, reviews=None):
    words = english_candidates(words, frequency, dictionary)
    reviews = load_reviews() if reviews is None else reviews
    flagged = foreign_candidates(words, frequency, foreign_dictionaries)
    pending = [
        f"{word} ({', '.join(f'{language}={value:.2f}' for language, value in frequencies.items())})"
        for word, frequencies in flagged.items() if word not in reviews
    ]
    if pending:
        raise ValueError(
            "Unreviewed foreign-word candidates: " + ", ".join(pending)
            + "\nRun --review-foreign and add keep/exclude decisions with reasons to " + FOREIGN_REVIEWS
        )
    words = [word for word in words if reviews.get(word.lower()) != "exclude"]
    names = {word.lower() for word in words}
    missing = [seed for seed in STARTING_SEEDS if seed.lower() not in names]
    if missing:
        raise ValueError(f"Starting seeds missing from filtered model vocabulary: {missing}")
    return words


def tokenizer_words(tokenizer):
    words = set()
    for token, token_id in tokenizer.get_vocab().items():
        if token.startswith("##") or token_id in tokenizer.all_special_ids:
            continue
        decoded = tokenizer.decode([token_id], clean_up_tokenization_spaces=False)
        # Only word-start tokens, not arbitrary byte/BPE continuation fragments.
        if not decoded.startswith(" "):
            continue
        word = decoded[1:]
        if not re.fullmatch(r"[A-Za-z]{3,}", word):
            continue
        words.add(word.lower())
    seeds = {seed.lower() for seed in STARTING_SEEDS}
    return [seed for seed in STARTING_SEEDS if seed.lower() in words] + [
        word.capitalize() for word in sorted(words - seeds)
    ]


def extract_words(tokenizer, frequency=zipf_frequency, dictionary=None, foreign_dictionaries=None, reviews=None):
    return filter_words(tokenizer_words(tokenizer), frequency, dictionary, foreign_dictionaries, reviews)


def last_token_pool(hidden, mask):
    if mask[:, -1].sum() == mask.shape[0]:
        return hidden[:, -1]
    lengths = mask.sum(dim=1) - 1
    return hidden[torch.arange(hidden.shape[0]), lengths]


def embed(words, tokenizer):
    device = "mps" if torch.backends.mps.is_available() else "cpu"
    model = AutoModel.from_pretrained(MODEL_DIR, dtype=torch.float32, local_files_only=True).to(device).eval()
    out = []
    with torch.no_grad():
        for i in range(0, len(words), 64):
            batch = [PROMPT + w for w in words[i : i + 64]]
            enc = tokenizer(batch, padding=True, truncation=True, max_length=64, return_tensors="pt").to(device)
            hidden = model(**enc).last_hidden_state
            vec = last_token_pool(hidden, enc["attention_mask"])[:, :DIM]
            out.append(F.normalize(vec, p=2, dim=1).cpu().numpy())
            print(f"  embedded {min(i + 64, len(words))}/{len(words)}", file=sys.stderr)
    return np.concatenate(out).astype(np.float32)


def _bases(word):
    """Candidate base forms for a conservatively de-inflected word (most specific first)."""
    out = []

    def stem(base):
        # Restored silent e (hoped -> hope) beats undoubling (hopped -> hop) beats plain (planted -> plant).
        # The bare stem must be 3+ letters so short words survive (seed is not see + d).
        if len(base) < 3:
            return
        out.append(base + "e")
        if len(base) >= 2 and base[-1] == base[-2] and base[-1] not in "aeiouls":
            out.append(base[:-1])
        out.append(base)

    if word.endswith("ies") and len(word) > 4:
        out.append(word[:-3] + "y")
    if word.endswith(("ches", "shes", "xes", "zes", "sses")):
        out.append(word[:-2])
    if word.endswith("s") and not word.endswith(("ss", "us", "is")):
        out.append(word[:-1])
    if word.endswith("ing"):
        stem(word[:-3])
    if word.endswith("ed"):
        stem(word[:-2])
    if word.endswith("ly") and len(word) >= 6:
        out.append(word[:-2])
    return [b for b in out if len(b) >= 3 and b != word]


def word_families(words):
    """Maps each word to the 1-based index of its inflection root within `words`."""
    index = {w.lower(): i for i, w in enumerate(words)}
    parent = list(range(len(words)))
    for i, w in enumerate(words):
        for base in _bases(w.lower()):
            if base in index:
                parent[i] = index[base]
                break
    roots = []
    for i in range(len(words)):
        r, hops = i, 0
        while parent[r] != r and hops < 8:
            r, hops = parent[r], hops + 1
        roots.append(r + 1)
    return np.array(roots, dtype=np.int32)


def pca_rotate(vecs):
    """Rotate vectors into their principal-component basis.

    The rotation is orthogonal, so every dot product (and therefore every combination result) is
    preserved, but energy is concentrated in the leading dimensions. The game uses this to prune
    candidates early with exact Cauchy-Schwarz bounds. Component signs are fixed by skewness so the
    output is deterministic and re-running on already-rotated vectors is a no-op.
    """
    vecs = vecs.astype(np.float64)
    _, _, vt = np.linalg.svd(vecs - vecs.mean(axis=0), full_matrices=False)
    proj = (vecs - vecs.mean(axis=0)) @ vt.T
    signs = np.where((proj**3).sum(axis=0) < 0, -1.0, 1.0)
    rotated = (vecs @ vt.T) * signs
    return (rotated / np.linalg.norm(rotated, axis=1, keepdims=True)).astype(np.float32)


def export(words, vecs, frequency=zipf_frequency):
    vecs = pca_rotate(vecs)

    # Bound memory as the tokenizer vocabulary is larger than a curated word list.
    k = min(HUB_K, len(words) - 1)
    hub = np.empty(len(words), dtype=np.float32)
    for start in range(0, len(words), 256):
        end = min(start + 256, len(words))
        sims = vecs[start:end] @ vecs.T
        sims[np.arange(end - start), np.arange(start, end)] = -np.inf
        hub[start:end] = np.partition(sims, -k, axis=1)[:, -k:].mean(axis=1)

    # 3 principal components drive each element's flower (hue, petal count, shape),
    # so semantically close elements grow similar-looking flowers. After pca_rotate they are
    # simply the first three (centred) coordinates.
    pcs = vecs[:, :3] - vecs[:, :3].mean(axis=0)
    pcs = np.tanh(pcs / pcs.std(axis=0)).astype(np.float32)
    freq = np.array([frequency(w.lower(), "en") for w in words], dtype=np.float32)
    family = word_families(words)

    os.makedirs(OUT_DIR, exist_ok=True)
    pcs.astype("<f4").tofile(os.path.join(OUT_DIR, "style.bin"))
    with open(os.path.join(OUT_DIR, "words.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(words) + "\n")
    vecs.astype("<f4").tofile(os.path.join(OUT_DIR, "vectors.bin"))
    hub.astype("<f4").tofile(os.path.join(OUT_DIR, "hub.bin"))
    freq.astype("<f4").tofile(os.path.join(OUT_DIR, "freq.bin"))
    family.astype("<i4").tofile(os.path.join(OUT_DIR, "family.bin"))
    with open(os.path.join(OUT_DIR, "meta.lua"), "w", encoding="utf-8") as f:
        f.write(
            f'return {{ count = {len(words)}, dim = {vecs.shape[1]}, '
            f'source = "model-tokenizer", basis = "pca" }}\n'
        )


def load_existing():
    with open(os.path.join(OUT_DIR, "words.txt"), encoding="utf-8") as f:
        words = f.read().splitlines()
    vecs = np.fromfile(os.path.join(OUT_DIR, "vectors.bin"), dtype="<f4")
    if vecs.size % len(words):
        raise ValueError("vectors.bin does not match words.txt")
    return words, vecs.reshape(len(words), -1)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--reuse", action="store_true")
    modes.add_argument("--review-foreign", action="store_true")
    args = parser.parse_args(argv)
    if DIM < 8 or DIM > 1024 or DIM % 8:
        raise ValueError("DIM must be a multiple of 8 between 8 and 1024")
    if args.reuse:
        words, vecs = load_existing()
        retained = set(filter_words(words))
        indices = [i for i, word in enumerate(words) if word in retained]
        removed = [word for word in words if word not in retained]
        if removed:
            print(f"Excluded {len(removed)} words: {', '.join(removed)}", file=sys.stderr)
        words, vecs = [words[i] for i in indices], vecs[indices]
    else:
        tokenizer = AutoTokenizer.from_pretrained(MODEL_DIR, padding_side="left", local_files_only=True)
        if args.review_foreign:
            flagged = foreign_candidates(english_candidates(tokenizer_words(tokenizer)))
            reviews = load_reviews()
            print("word\ten_zipf\tlanguage\tforeign_zipf\tdecision")
            for word, frequencies in flagged.items():
                for language, foreign in frequencies.items():
                    if language != "en":
                        print(f"{word}\t{frequencies['en']:.2f}\t{language}\t{foreign:.2f}"
                              f"\t{reviews.get(word, 'REVIEW')}")
            return
        words = extract_words(tokenizer)
        vecs = embed(words, tokenizer)
    print(f"{len(words)} words, dim {vecs.shape[1]}", file=sys.stderr)
    export(words, vecs)
    print("done", file=sys.stderr)


if __name__ == "__main__":
    main()
