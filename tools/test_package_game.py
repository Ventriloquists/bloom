from pathlib import Path
import tempfile
import unittest
import zipfile

from tools.package_game import build_love, REQUIRED


class PackagingTests(unittest.TestCase):
    def test_complete_clean_reproducible_archive(self):
        with tempfile.TemporaryDirectory() as directory:
            first, second = Path(directory) / "first.love", Path(directory) / "second.love"
            build_love(first)
            build_love(second)
            self.assertEqual(first.read_bytes(), second.read_bytes())
            with zipfile.ZipFile(first) as archive:
                names = set(archive.namelist())
                self.assertTrue(REQUIRED <= names)
                self.assertIn("licenses/SCOWL-Copyright.txt", names)
                self.assertIn("licenses/french-NOTICE.txt", names)
                for notice in ("german-NOTICE.txt", "german-GPL-2.0.txt", "german-GPL-3.0.txt",
                               "spanish-NOTICE.txt", "spanish-LICENSE.txt"):
                    self.assertIn("licenses/" + notice, names)
                self.assertIn("assets/fonts/OFL-ArchivoBlack.txt", names)
                self.assertIn("assets/fonts/OFL-SpaceMono.txt", names)
                self.assertIn("licenses/wordfreq-LICENSE.txt", names)
                self.assertIn("licenses/wordfreq-NOTICE.txt", names)
                self.assertFalse(any(
                    name.startswith(("game/", "tools/", "Qwen", "love.app"))
                    or name.endswith((".sav", ".bak")) or ".DS_Store" in name
                    for name in names
                ))
                self.assertIsNone(archive.testzip())


if __name__ == "__main__":
    unittest.main()
