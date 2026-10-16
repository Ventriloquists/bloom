import unittest

import numpy as np
from transformers import AutoTokenizer
from wordfreq import zipf_frequency

from build_embeddings import DIM, MODEL_DIR, OUT_DIR, STARTING_SEEDS, extract_words, pca_rotate


class TokenizerStub:
    all_special_ids = [99]

    def __init__(self):
        self.tokens = {
            **{i: " " + seed for i, seed in enumerate(STARTING_SEEDS)},
            10: " garden", 11: " Garden", 12: "garden", 13: " ##fragment",
            14: " 123", 15: " !!!", 16: " a", 17: " an", 18: " abcdefghijklmnop",
            19: " xyzzy", 20: " café", 21: " two words", 22: " ing",
            23: " abc", 24: " abcdefghijklmno", 25: " fragment", 99: " special",
        }

    def get_vocab(self):
        return {("##fragment" if i == 25 else str(i)): i for i in self.tokens}

    def decode(self, ids, **kwargs):
        return self.tokens[ids[0]]


class VocabularyTests(unittest.TestCase):
    def test_filter_pipeline(self):
        def frequency(word, language):
            self.assertEqual(language, "en")
            return 0 if word in {"xyzzy", "ing"} else 0.01

        self.assertEqual(
            extract_words(TokenizerStub(), frequency),
            list(STARTING_SEEDS) + ["Abc", "Abcdefghijklmno", "Abcdefghijklmnop", "Garden"],
        )

    def test_missing_seeds_fail_explicitly(self):
        with self.assertRaisesRegex(ValueError, "Starting seeds missing"):
            extract_words(TokenizerStub(), lambda word, lang: 0)

    def test_export_matches_model_vocabulary(self):
        tokenizer = AutoTokenizer.from_pretrained(MODEL_DIR, local_files_only=True)
        words = extract_words(tokenizer)
        with open(f"{OUT_DIR}/words.txt", encoding="utf-8") as source:
            self.assertEqual(source.read().splitlines(), words)
        self.assertGreater(len(words), len(STARTING_SEEDS))
        self.assertEqual(len(words), len(set(word.lower() for word in words)))
        for word in words:
            self.assertRegex(word, r"^[A-Za-z]{3,}$")
            self.assertGreater(zipf_frequency(word.lower(), "en"), 0)
        vectors = np.fromfile(f"{OUT_DIR}/vectors.bin", dtype="<f4").reshape(len(words), DIM)
        np.testing.assert_allclose(np.linalg.norm(vectors, axis=1), 1, atol=1e-5)
        for name, size in (("hub", len(words)), ("style", len(words) * 3), ("freq", len(words))):
            values = np.fromfile(f"{OUT_DIR}/{name}.bin", dtype="<f4")
            self.assertEqual(values.size, size)
            self.assertTrue(np.isfinite(values).all())
        freq = np.fromfile(f"{OUT_DIR}/freq.bin", dtype="<f4")
        for i in range(0, len(words), 997):
            self.assertAlmostEqual(freq[i], zipf_frequency(words[i].lower(), "en"), places=5)
        with open(f"{OUT_DIR}/meta.lua", encoding="utf-8") as meta:
            self.assertIn('basis = "pca"', meta.read())
        # Exported vectors are already in their PCA basis: energy is front-loaded.
        energy = (vectors.astype(np.float64) ** 2).mean(axis=0)
        self.assertGreater(energy[:64].sum(), energy[-64:].sum() * 4)


class RotationTests(unittest.TestCase):
    def setUp(self):
        rng = np.random.default_rng(3)
        raw = rng.normal(size=(400, 32)) * np.linspace(0.2, 3, 32)
        self.vecs = (raw / np.linalg.norm(raw, axis=1, keepdims=True)).astype(np.float32)

    def test_rotation_preserves_dot_products(self):
        rotated = pca_rotate(self.vecs)
        np.testing.assert_allclose(rotated @ rotated.T, self.vecs @ self.vecs.T, atol=1e-5)

    def test_rotation_front_loads_variance(self):
        variance = pca_rotate(self.vecs).var(axis=0)
        self.assertTrue(np.all(np.diff(variance) <= 1e-6))

    def test_rotation_is_idempotent(self):
        once = pca_rotate(self.vecs)
        np.testing.assert_allclose(pca_rotate(once), once, atol=1e-5)


if __name__ == "__main__":
    unittest.main()
