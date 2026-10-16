"""Build the English dictionary that gates the element vocabulary.

Usage: tools/.venv/bin/python -m tools.build_dictionary
Downloads SCOWL 2020.12.07 (http://wordlist.aspell.net/) and writes:
  english_words.txt   - lowercase dictionary entries, one per line
  SCOWL-Copyright.txt - the SCOWL license notice
Keeps words, proper names and capitalised words up to size 70 for US/UK/CA/AU spellings.
Abbreviations, contractions, hacker jargon and acronyms (e.g. MHz, iOS) are excluded.
"""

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


def main():
    with urllib.request.urlopen(URL) as response:
        archive = response.read()
    if hashlib.sha256(archive).hexdigest() != SHA256:
        raise ValueError("SCOWL archive checksum mismatch")
    words, notice = build(archive)
    with open(OUT, "w", encoding="utf-8") as f:
        f.write("\n".join(words) + "\n")
    with open(os.path.join(HERE, "SCOWL-Copyright.txt"), "wb") as f:
        f.write(notice)
    print(f"{len(words)} dictionary words")


if __name__ == "__main__":
    main()
