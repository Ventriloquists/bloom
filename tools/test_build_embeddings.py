from contextlib import redirect_stdout
import io
from pathlib import Path
import tarfile
import tempfile
import unittest
from unittest.mock import patch

import numpy as np
from transformers import AutoTokenizer
from wordfreq import zipf_frequency

import build_embeddings
import build_dictionary
from build_dictionary import VERSION, accept, build, build_headwords, download
from build_embeddings import (
    DIM, FOREIGN_DICTIONARIES, MODEL_DIR, OUT_DIR, STARTING_SEEDS, extract_words, filter_words,
    foreign_candidates, load_dictionary, load_reviews, pca_rotate,
)


class TokenizerStub:
    all_special_ids = [99]

    def __init__(self):
        self.tokens = {
            **{i: " " + seed for i, seed in enumerate(STARTING_SEEDS)},
            10: " garden", 11: " Garden", 12: "garden", 13: " ##fragment",
            14: " 123", 15: " !!!", 16: " a", 17: " an", 18: " abcdefghijklmnop",
            19: " xyzzy", 20: " café", 21: " two words", 22: " ing",
            23: " abc", 24: " abcdefghijklmno", 25: " fragment", 26: " bereich",
            27: " confl", 99: " special",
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

        dictionary = {seed.lower() for seed in STARTING_SEEDS} | {
            "garden", "fragment", "xyzzy", "ing", "abc", "abcdefghijklmno", "abcdefghijklmnop",
        }
        self.assertEqual(
            extract_words(TokenizerStub(), frequency, dictionary, foreign_dictionaries={}, reviews={}),
            list(STARTING_SEEDS) + ["Abc", "Abcdefghijklmno", "Abcdefghijklmnop", "Garden"],
        )

    def test_missing_seeds_fail_explicitly(self):
        with self.assertRaisesRegex(ValueError, "Starting seeds missing"):
            extract_words(TokenizerStub(), lambda word, lang: 0, {"water", "fire"})

    def test_export_matches_model_vocabulary(self):
        tokenizer = AutoTokenizer.from_pretrained(MODEL_DIR, local_files_only=True)
        words = extract_words(tokenizer)
        with open(f"{OUT_DIR}/words.txt", encoding="utf-8") as source:
            self.assertEqual(source.read().splitlines(), words)
        self.assertGreater(len(words), len(STARTING_SEEDS))
        self.assertEqual(len(words), len(set(word.lower() for word in words)))
        dictionary = load_dictionary()
        reviews = load_reviews()
        for word, decision in reviews.items():
            if decision == "exclude":
                self.assertNotIn(word.capitalize(), words)
            else:
                self.assertIn(word.capitalize(), words)
        for word in words:
            self.assertRegex(word, r"^[A-Za-z]{3,}$")
            self.assertIn(word.lower(), dictionary)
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
        family = np.fromfile(f"{OUT_DIR}/family.bin", dtype="<i4")
        self.assertEqual(family.size, len(words))
        self.assertTrue(np.all((family >= 1) & (family <= len(words))))
        with open(f"{OUT_DIR}/meta.lua", encoding="utf-8") as meta:
            text = meta.read()
            self.assertIn('basis = "pca"', text)
            self.assertIn(f"count = {len(words)}", text)
            self.assertIn(f"dim = {DIM}", text)
        # Exported vectors are already in their PCA basis: energy is front-loaded.
        energy = (vectors.astype(np.float64) ** 2).mean(axis=0)
        self.assertGreater(energy[:64].sum(), energy[-64:].sum() * 4)


class ForeignWordTests(unittest.TestCase):
    def test_exact_frequency_boundaries(self):
        for language in ("fr", "de", "es"):
            for english, foreign, expected in (
                (2.66, 5.16, True), (3.0, 5.16, False), (2.99, 4.49, True),
                (1.49, 2.99, False), (1.50, 3.0, True), (2.6, 4.1, True),
                (2.6, 4.09, False),
            ):
                with self.subTest(language=language, english=english, foreign=foreign):
                    flagged = foreign_candidates(
                        ["Word", "WORD"],
                        lambda word, lang: english if lang == "en" else foreign,
                        {language: {"word"}},
                    )
                    self.assertEqual(
                        flagged, {"word": {"en": english, language: foreign}} if expected else {},
                    )
        self.assertEqual(foreign_candidates(["Feu"], lambda word, lang: 0, {}), {})

    def test_dictionary_membership_and_frequency_must_match_the_same_language(self):
        frequency = lambda word, lang: {"en": 2, "fr": 5, "de": 6, "es": 2.5}[lang]
        self.assertEqual(foreign_candidates(["Word"], frequency, {"es": {"word"}, "de": set()}), {})
        self.assertEqual(
            foreign_candidates(["Word"], frequency, {"fr": {"word"}, "de": {"word"}, "es": {"word"}}),
            {"word": {"en": 2, "fr": 5, "de": 6}},
        )

    def test_reviewed_filter_preserves_shared_words_loans_names_and_rare_english(self):
        keep = [
            "Air", "Chat", "Pain", "Coin", "Chef", "Menu", "Sushi", "Parfait", "Milieu",
            "Loin", "Tableau", "Installer", "Signer", "Lille", "Donne", "Ember", "Fjord",
            "Llama", "Leer", "Welt", "Wort", "Gratis", "Gift", "Kind", "Pie", "Dado",
            "Amigo", "Spiel", "Graz", "Essen", "Mercado", "Dort", "Largo",
        ]
        words = list(STARTING_SEEDS) + [
            "Feu", "Oui", "Menschen", "Frauen", "Bueno", "Dato", "Feuer", "Fuego", "Wasser", "Agua",
        ] + keep
        filtered = filter_words(words)
        self.assertEqual(filtered, list(STARTING_SEEDS) + keep)
        self.assertEqual(filter_words(filtered), filtered)
        self.assertIn("loin", foreign_candidates(keep))
        self.assertIn("parfait", foreign_candidates(keep))
        flags = foreign_candidates(keep)
        self.assertEqual(set(flags["leer"]), {"en", "de", "es"})
        self.assertIn("es", flags["llama"])
        self.assertIn("de", flags["welt"])
        self.assertFalse({"gift", "kind", "pie", "wind"} & flags.keys())

    def test_unreviewed_candidate_blocks_export_until_reviewed(self):
        words = list(STARTING_SEEDS) + ["Word"]
        dictionary = {word.lower() for word in words}
        frequency = lambda word, lang: 2 if lang == "en" else 5
        for language in ("fr", "de", "es"):
            with self.subTest(language=language):
                foreign = {language: {"word"}}
                with self.assertRaisesRegex(ValueError, rf"word \(en=2.00, {language}=5.00\)"):
                    filter_words(words, frequency, dictionary, foreign, {})
                self.assertEqual(
                    filter_words(words, frequency, dictionary, foreign, {"word": "keep"}), words,
                )
                self.assertEqual(
                    filter_words(words, frequency, dictionary, foreign, {"word": "exclude"}),
                    list(STARTING_SEEDS),
                )

    def test_reviews_do_not_bypass_english_gate_or_restore_exclusions(self):
        words = list(STARTING_SEEDS) + ["Feu", "Fragment", "Garden"]
        dictionary = {word.lower() for word in words} - {"fragment"}
        frequency = lambda word, lang: 0 if word == "garden" else 5
        self.assertEqual(
            filter_words(words, frequency, dictionary, {},
                         {"feu": "exclude", "fragment": "keep", "garden": "keep"}),
            list(STARTING_SEEDS),
        )
        with self.assertRaisesRegex(ValueError, "Starting seeds missing"):
            filter_words(words, frequency, dictionary, {}, {"fire": "exclude"})

    def test_review_file_validation(self):
        header = "word\tdecision\treason\n"
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "reviews.tsv"
            for content in (
                "word\taction\treason\nfeu\texclude\tFrench fire\n",
                header + "feu\tmaybe\tUnknown\n",
                header + "Feu\texclude\tFrench fire\n",
                header + "feu\texclude\t\n",
                header + "feu\texclude\n",
                header + "feu\texclude\tFrench fire\textra\n",
                header + "feu\texclude\tFrench fire\nfeu\tkeep\tDuplicate\n",
            ):
                with self.subTest(content=content):
                    path.write_text(content)
                    with self.assertRaises(ValueError):
                        load_reviews(path)
            path.write_text("# review\n" + header + "feu\texclude\tFrench fire\n")
            self.assertEqual(load_reviews(path), {"feu": "exclude"})

    def test_reuse_filters_matching_vector_rows_without_loading_model(self):
        words = list(STARTING_SEEDS) + ["Feu", "Air", "Oui", "Milieu", "Menschen", "Bueno", "Llama"]
        vectors = np.arange(len(words) * 8, dtype=np.float32).reshape(len(words), 8)
        with (patch.object(build_embeddings, "load_existing", return_value=(words, vectors)),
              patch.object(build_embeddings, "export") as export,
              patch.object(build_embeddings, "embed") as embed,
              patch.object(build_embeddings.AutoTokenizer, "from_pretrained") as tokenizer):
            build_embeddings.main(["--reuse"])
        self.assertEqual(export.call_args.args[0], list(STARTING_SEEDS) + ["Air", "Milieu", "Llama"])
        np.testing.assert_array_equal(export.call_args.args[1], vectors[[0, 1, 2, 3, 4, 6, 8, 11]])
        embed.assert_not_called()
        tokenizer.assert_not_called()

    def test_reuse_does_not_export_unreviewed_words(self):
        words = list(STARTING_SEEDS) + ["Menschen", "Bueno"]
        vectors = np.zeros((len(words), 8), dtype=np.float32)
        with (patch.object(build_embeddings, "load_existing", return_value=(words, vectors)),
              patch.object(build_embeddings, "load_reviews", return_value={}),
              patch.object(build_embeddings, "export") as export):
            with self.assertRaisesRegex(ValueError, "Unreviewed foreign-word candidates"):
                build_embeddings.main(["--reuse"])
        export.assert_not_called()

    def test_review_command_reports_pending_candidates_without_writing(self):
        tokenizer = TokenizerStub()
        tokenizer.tokens.update({30: " feu", 31: " oui", 32: " loin", 33: " menschen", 34: " bueno",
                                 35: " leer"})
        output = io.StringIO()
        with (patch.object(build_embeddings.AutoTokenizer, "from_pretrained", return_value=tokenizer),
              patch.object(build_embeddings, "load_reviews", return_value={}),
              patch.object(build_embeddings, "export") as export,
              patch.object(build_embeddings, "embed") as embed,
              redirect_stdout(output)):
            build_embeddings.main(["--review-foreign"])
        self.assertIn("feu\t2.66\tfr\t5.16\tREVIEW", output.getvalue())
        self.assertIn("loin\t2.75\tfr\t5.39\tREVIEW", output.getvalue())
        self.assertIn("menschen\t2.13\tde\t5.89\tREVIEW", output.getvalue())
        self.assertIn("bueno\t2.93\tes\t5.70\tREVIEW", output.getvalue())
        self.assertIn("leer\t2.59\tde\t4.60\tREVIEW", output.getvalue())
        self.assertIn("leer\t2.59\tes\t5.15\tREVIEW", output.getvalue())
        export.assert_not_called()
        embed.assert_not_called()


class DictionaryTests(unittest.TestCase):
    def test_headwords_preserve_accents_and_do_not_expand_flags(self):
        data = "8\nfeu/X.\nFeu/F.\nchat/S.\ncafé/S.\narc-en-ciel/S.\nété\nParis/M\noui\n"
        self.assertEqual(build_headwords(data.encode()), ["chat", "feu", "oui", "paris"])
        german = "4\nGift/S\nHäuser/N\nfür\nWelt/EP\n"
        self.assertEqual(build_headwords(german.encode("iso-8859-1"), "iso-8859-1"), ["gift", "welt"])
        self.assertEqual(build_headwords("3\nbueno/S\naño/S\nfuego/S\n".encode()), ["bueno", "fuego"])
        for data in (b"", b"feu/X.\n", b"1\n123\n"):
            with self.subTest(data=data), self.assertRaises(ValueError):
                build_headwords(data)

    def test_checked_in_foreign_dictionaries(self):
        for language, example in (("fr", "feu"), ("de", "feuer"), ("es", "fuego")):
            with self.subTest(language=language):
                words = Path(FOREIGN_DICTIONARIES[language]).read_text().splitlines()
                self.assertEqual(words, sorted(set(words)))
                self.assertIn(example, words)
                self.assertTrue(all(word.isascii() and word.isalpha() and word.islower() for word in words))

    def test_language_builds_decode_headwords_and_notices_without_cross_writes(self):
        for language, source in build_dictionary.FOREIGN_SOURCES.items():
            with self.subTest(language=language), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                tools = root / "tools"
                tools.mkdir()
                (root / "game/licenses").mkdir(parents=True)
                data = "2\nWelt/S\ncafé/S\n".encode(source["encoding"])
                notice = "Copyright café\n".encode(source["encoding"])
                with (patch.object(build_dictionary, "HERE", str(tools)),
                      patch.object(build_dictionary, "download",
                                   side_effect=[data] + [notice] * len(source["notices"])) as fetch,
                      redirect_stdout(io.StringIO())):
                    build_dictionary.main(["--" + language])
                self.assertEqual((tools / (language + "_words.txt")).read_text(), "welt\n")
                self.assertEqual(len(list(tools.iterdir())), 1)
                for _, destination, _ in source["notices"]:
                    self.assertEqual((root / "game/licenses" / destination).read_text(), "Copyright café\n")
                fetch.assert_any_call(
                    build_dictionary.FOREIGN_URL + source["directory"] + "/" + source["file"],
                    source["sha256"],
                )

    def test_dictionary_checksum_is_required(self):
        with patch("build_dictionary.urllib.request.urlopen", return_value=io.BytesIO(b"dictionary")):
            with self.assertRaisesRegex(ValueError, "checksum mismatch"):
                download("https://example.invalid/dictionary", "0" * 64)

    def test_accepts_words_and_names_but_not_acronyms(self):
        for entry in ("garden", "Boston", "McDonald", "JavaScript", "iPhone"):
            self.assertTrue(accept(entry), entry)
        for entry in ("MHz", "iOS", "CNN", "TV", "ox", "o'clock", "café"):
            self.assertFalse(accept(entry), entry)

    def test_build_selects_categories_and_sizes(self):
        lists = {
            "english-words.10": "garden\nox\n",
            "american-proper-names.50": "Boston\nCNN\n",
            "english-upper.70": "French\n",
            "english-words.80": "obscure\n",
            "english-abbreviations.10": "etc\n",
            "english-contractions.10": "isn't\n",
            "special-hacker.50": "grep\n",
        }
        buffer = io.BytesIO()
        with tarfile.open(fileobj=buffer, mode="w:gz") as tar:
            files = {f"final/{name}": text for name, text in lists.items()}
            files["Copyright"] = "notice"
            for name, text in files.items():
                data = text.encode("iso-8859-1")
                info = tarfile.TarInfo(f"scowl-{VERSION}/{name}")
                info.size = len(data)
                tar.addfile(info, io.BytesIO(data))
        words, notice = build(buffer.getvalue())
        self.assertEqual(words, ["boston", "french", "garden"])
        self.assertEqual(notice, b"notice")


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
