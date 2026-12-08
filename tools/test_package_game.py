from html.parser import HTMLParser
import json
from pathlib import Path
import struct
import tempfile
import unittest
from urllib.parse import urljoin, urlsplit
import xml.etree.ElementTree as ET
import zipfile

from tools.package_game import archive_files, build_love, build_windows, REQUIRED, ROOT, WEB_PAGE_FILES


class PageMetadata(HTMLParser):
    def __init__(self, html):
        super().__init__()
        self.meta = {}
        self.links = {}
        self.title = ""
        self.structured_data = ""
        self.in_head = False
        self.in_title = False
        self.in_schema = False
        self.feed(html)

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "head":
            self.in_head = True
        if not self.in_head:
            return
        if tag == "meta":
            key = attrs.get("property") or attrs.get("name")
            if key:
                self.meta.setdefault(key, []).append(attrs.get("content"))
        elif tag == "link":
            self.links.setdefault(attrs.get("rel"), []).append(attrs.get("href"))
        elif tag == "title":
            self.in_title = True
        elif tag == "script":
            self.in_schema = attrs.get("type") == "application/ld+json"

    def handle_endtag(self, tag):
        if tag == "head":
            self.in_head = False
        elif tag == "title":
            self.in_title = False
        elif tag == "script":
            self.in_schema = False

    def handle_data(self, data):
        if self.in_title:
            self.title += data
        elif self.in_schema:
            self.structured_data += data


class PackagingTests(unittest.TestCase):
    def test_windows_bundle_fuses_game_and_keeps_runtime_libraries(self):
        with tempfile.TemporaryDirectory() as directory:
            runtime = Path(directory)
            for name in ("love.exe", "lovec.exe", "love.dll", "SDL2.dll", "lua51.dll",
                         "OpenAL32.dll", "license.txt", "game.love"):
                (runtime / name).write_bytes(name.encode())
            output = runtime / "game.zip"
            build_windows(runtime, runtime / "game.love", output)
            with zipfile.ZipFile(output) as archive:
                self.assertEqual(archive.read("Bloomcraft.exe"), b"love.exegame.love")
                self.assertEqual(set(archive.namelist()), {
                    "Bloomcraft.exe", "love.dll", "SDL2.dll", "lua51.dll", "OpenAL32.dll", "license.txt",
                })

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


class WebMetadataTests(unittest.TestCase):
    canonical = "https://ventriloquists.ai/bloom/"
    web = ROOT / "tools/web"

    @classmethod
    def setUpClass(cls):
        cls.page = PageMetadata((cls.web / "index.html").read_text())

    def test_canonical_and_social_metadata_are_static_and_consistent(self):
        meta = self.page.meta
        self.assertEqual(self.page.links["canonical"], [self.canonical])
        self.assertEqual(meta["og:url"], [self.canonical])
        self.assertEqual(meta["og:type"], ["website"])
        self.assertEqual(meta["og:site_name"], ["Bloomcraft"])
        self.assertEqual(meta["twitter:card"], ["summary_large_image"])
        self.assertEqual(meta["og:title"], [self.page.title])
        self.assertEqual(meta["twitter:title"], [self.page.title])
        self.assertEqual(meta["og:description"], meta["description"])
        self.assertEqual(meta["twitter:description"], meta["description"])
        self.assertTrue(meta["description"][0])
        self.assertIn("max-image-preview:large", meta["robots"][0])

    def test_social_image_matches_metadata_and_is_crawler_friendly(self):
        meta = self.page.meta
        image_url = self.canonical + "social-card.png"
        for key in ("og:image", "og:image:secure_url", "twitter:image"):
            self.assertEqual(meta[key], [image_url])
        self.assertEqual(meta["og:image:type"], ["image/png"])
        self.assertEqual(meta["og:image:alt"], meta["twitter:image:alt"])
        self.assertTrue(meta["og:image:alt"][0])
        image = (self.web / "social-card.png").read_bytes()
        self.assertEqual(image[:8], b"\x89PNG\r\n\x1a\n")
        self.assertEqual(image[12:16], b"IHDR")
        dimensions = struct.unpack(">II", image[16:24])
        self.assertEqual(dimensions, (1200, 630))
        self.assertEqual(dimensions, (
            int(meta["og:image:width"][0]), int(meta["og:image:height"][0]),
        ))
        self.assertLess(len(image), 1_000_000)

    def test_structured_data_and_sitemap_use_canonical_url(self):
        schema = json.loads(self.page.structured_data)
        self.assertEqual(schema["@context"], "https://schema.org")
        self.assertEqual(schema["@type"], "VideoGame")
        self.assertEqual(schema["@id"], self.canonical + "#game")
        self.assertEqual(schema["url"], self.canonical)
        self.assertEqual(schema["name"], self.page.meta["og:site_name"][0])
        self.assertEqual(schema["description"], self.page.meta["description"][0])
        self.assertEqual(schema["image"], self.page.meta["og:image"][0])
        self.assertIs(schema["isAccessibleForFree"], True)
        self.assertEqual(self.page.links["sitemap"], ["sitemap.xml"])
        sitemap = ET.parse(self.web / "sitemap.xml")
        self.assertEqual([
            entry.text for entry in sitemap.findall(
                "{http://www.sitemaps.org/schemas/sitemap/0.9}url/"
                "{http://www.sitemaps.org/schemas/sitemap/0.9}loc"
            )
        ], [self.canonical])

    def test_linked_assets_are_in_web_package_and_work_under_subpath(self):
        assets = {"social-card.png", "sitemap.xml"}
        for rel in ("icon", "apple-touch-icon", "manifest", "sitemap"):
            for href in self.page.links[rel]:
                resolved = urljoin(self.canonical, href)
                self.assertTrue(resolved.startswith(self.canonical), resolved)
                assets.add(urlsplit(resolved).path.removeprefix("/bloom/"))
        self.assertTrue(assets <= set(WEB_PAGE_FILES))
        self.assertNotIn("social-card.svg", WEB_PAGE_FILES)
        with tempfile.TemporaryDirectory() as directory:
            destination = Path(directory) / "web-assets.zip"
            archive_files(destination, {name: self.web / name for name in WEB_PAGE_FILES})
            with zipfile.ZipFile(destination) as archive:
                for name in WEB_PAGE_FILES:
                    self.assertEqual(archive.read(name), (self.web / name).read_bytes())
                self.assertIsNone(archive.testzip())


if __name__ == "__main__":
    unittest.main()
