"""Build the dictionaries that gate the element vocabulary.

Usage: tools/.venv/bin/python -m tools.build_dictionary [--french | --german | --spanish]
Downloads SCOWL 2020.12.07 (http://wordlist.aspell.net/) and writes:
  english_words.txt   - lowercase dictionary entries, one per line
  SCOWL-Copyright.txt - the SCOWL license notice
Keeps words, proper names and capitalised words up to size 70 for US/UK/CA/AU spellings.
Abbreviations, contractions, hacker jargon and acronyms (e.g. MHz, iOS) are excluded.
Language flags download pinned LibreOffice headwords instead, writing the corresponding
tools/<language>_words.txt and game/licenses/ notices. No affixes are expanded.
"""

import argparse
import hashlib
import io
import os
import re
import tarfile
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "english_words.txt")
VERSION = "2020.12.07"
URL = f"https://downloads.sourceforge.net/project/wordlist/SCOWL/{VERSION}/scowl-{VERSION}.tar.gz"
SHA256 = "5587667caa20c4891390c2d42dbb4d5c4c3f41bee77af1457ece3ba23fb859cc"
MAX_SIZE = 70
REGIONS = ("english", "american", "british", "british_z", "canadian", "australian", "variant_1")
KINDS = ("words", "proper-names", "upper")
LIST = re.compile(rf"scowl-{VERSION}/final/({'|'.join(REGIONS)})-({'|'.join(KINDS)})\.(\d+)")
FOREIGN_REVISION = "4f1df64b2e8e14751aa7c2205d170ca016071315"
FOREIGN_URL = f"https://raw.githubusercontent.com/LibreOffice/dictionaries/{FOREIGN_REVISION}/"
FOREIGN_SOURCES = {
    "french": {
        "directory": "fr_FR/dictionaries", "file": "fr.dic", "encoding": "utf-8-sig",
        "sha256": "b78a868e31dd6e373b6c3217969afb898a9acde828a5e7ef97308da42218c88c",
        "notices": [
            ("README_dict_fr.txt", "french-NOTICE.txt",
             "4a25abf740ad6ba5e8d0cfc0d2ffadc3c13c303f8fe389f323b061a389350f83"),
        ],
    },
    "german": {
        "directory": "de", "file": "de_DE_frami.dic", "encoding": "iso-8859-1",
        "sha256": "4ca3c958b0e5545910999bc246f668840bf8ede3df8e5e6790d05edd5a586c38",
        "notices": [
            ("README_de_DE_frami.txt", "german-NOTICE.txt",
             "c141f4f79c428b7348b5012836f4ad3db4d124f288f15effc22696dc876512ae"),
            ("COPYING_GPLv2", "german-GPL-2.0.txt",
             "e7431ac20e815b6797369e802f9e4bb1b0082485060d8b096235f035d741bd89"),
            ("COPYING_GPLv3", "german-GPL-3.0.txt",
             "8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903"),
        ],
    },
    "spanish": {
        "directory": "es", "file": "es_ES.dic", "encoding": "utf-8-sig",
        "sha256": "6975dddec3d5d2c676069537bc67b4b5f786c65c5d4cf6703a82acf779ac9ec1",
        "notices": [
            ("README_hunspell_es.txt", "spanish-NOTICE.txt",
             "0b5c39a863ecb61f5c5631ec1cd977667ef9bda6da6f90e80e9fc0edcbfadd97"),
            ("LICENSE.md", "spanish-LICENSE.txt",
             "2b70fd5cb8d3b34cc6ae322c969557a2270b99017594addb2531ef5ffd9e1b17"),
        ],
    },
}


def accept(entry):
    """3+ ASCII letters, without runs of capitals that mark acronyms and units."""
    return re.fullmatch(r"[A-Za-z]{3,}", entry) is not None and re.search(r"[A-Z]{2}", entry) is None


def build(archive):
    words = set()
    with tarfile.open(fileobj=io.BytesIO(archive)) as tar:
        for member in tar.getmembers():
            match = LIST.fullmatch(member.name)
            if match and int(match.group(3)) <= MAX_SIZE:
                text = tar.extractfile(member).read().decode("iso-8859-1")
                words.update(entry.lower() for entry in text.split() if accept(entry))
        notice = tar.extractfile(f"scowl-{VERSION}/Copyright").read()
    return sorted(words), notice


def build_headwords(data, encoding="utf-8-sig"):
    lines = data.decode(encoding).splitlines()
    if not lines or not lines[0].isdigit():
        raise ValueError("Dictionary is missing its Hunspell count header")
    words = set()
    for line in lines[1:]:
        if not line.strip():
            continue
        word = line.split()[0].split("/")[0]
        if re.fullmatch(r"[A-Za-z]{3,}", word):
            words.add(word.lower())
    if not words:
        raise ValueError("Dictionary contains no eligible headwords")
    return sorted(words)


def download(url, checksum):
    with urllib.request.urlopen(url, timeout=60) as response:
        data = response.read()
    if hashlib.sha256(data).hexdigest() != checksum:
        raise ValueError(f"Dictionary source checksum mismatch: {url}")
    return data


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    languages = parser.add_mutually_exclusive_group()
    for language in FOREIGN_SOURCES:
        languages.add_argument(
            "--" + language, dest="language", action="store_const", const=language,
            help=f"regenerate {language} headwords and notices",
        )
    args = parser.parse_args(argv)
    if args.language:
        source = FOREIGN_SOURCES[args.language]
        base = FOREIGN_URL + source["directory"] + "/"
        words = build_headwords(download(base + source["file"], source["sha256"]), source["encoding"])
        notices = [
            (os.path.join(HERE, "..", "game", "licenses", destination),
             download(base + filename, checksum).decode(source["encoding"]).encode("utf-8"))
            for filename, destination, checksum in source["notices"]
        ]
        out = os.path.join(HERE, args.language + "_words.txt")
    else:
        words, notice = build(download(URL, SHA256))
        out = OUT
        notices = [(os.path.join(HERE, "SCOWL-Copyright.txt"), notice)]
    with open(out, "w", encoding="utf-8") as f:
        f.write("\n".join(words) + "\n")
    for notice_path, notice in notices:
        with open(notice_path, "wb") as f:
            f.write(notice)
    print(f"{len(words)} dictionary words: {out}")


if __name__ == "__main__":
    main()
