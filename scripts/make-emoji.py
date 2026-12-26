#!/usr/bin/env python3
"""Makes assets/plugins/emoji out of Unicode's emoji and CLDR's names for them.

    python3 -I scripts/make-emoji.py en tr          what the repository has
    python3 -I scripts/make-emoji.py en tr de       German as well; any language of CLDR will do

The first language is the one that is shown, all of them are searched. The result is committed, so nobody needs this
to build. It downloads two files of fixed versions, 36 MB, and keeps nothing. docs/LISTS.md explains the list.
"""
import collections, hashlib, io, json, pathlib, re, sys, unicodedata, urllib.request, zipfile
import xml.etree.ElementTree as ET

OUT = pathlib.Path(__file__).resolve().parent.parent / "assets/plugins/emoji"
EMOJI = ("https://www.unicode.org/Public/18.0.0/emoji/emoji-test.txt",
         "8f3735cda1f92a779d78af67cf86066bb1f07143dc22f2ac29394d9bc57ab21a")
CLDR = ("https://www.unicode.org/Public/cldr/49/cldr-common-49.zip",
        "78403d8d6fb1fed6e208bf9001bf5be00bb5abfd9f8110dae062bf49309d6a89")
TONES = "🏻🏼🏽🏾🏿"
STYLE = "\ufe0f"


def fetch(source):
    url, digest = source
    data = urllib.request.urlopen(url, timeout=300).read()
    if hashlib.sha256(data).hexdigest() != digest:
        sys.exit(f"{url}: wrong checksum")
    return data


def without(text, what):
    return "".join(c for c in text if c not in what)


def seen(name):
    """A name as a list may have it: one plain space for every other space and unseen character, no `|`."""
    return " ".join("".join(" " if c == "|" or unicodedata.category(c)[0] in "ZC" else c for c in name).split())


def tokens(text):
    return "".join(c if unicodedata.category(c)[0] in "LMN" else " " for c in text).split()


def folded(word):
    """What Yobu compares: small letters without their accents, and one i for all four of the Turkish."""
    return "".join(c for c in unicodedata.normalize("NFD", word.lower()) if not "\u0300" <= c < "\u0332").replace("ı", "i")


def emoji(text):
    """(group, the emoji without a tone, those with one) for each, in Unicode's order. Pairs of people come with
    every mix of two tones; the five where both have the same stand first."""
    all, named, group = {}, {}, ""
    for line in text.splitlines():
        if line.startswith("# group: "):
            group = line[9:]
        elif "; fully-qualified" in line:
            e = "".join(chr(int(c, 16)) for c in line.split(";")[0].split())
            name = re.search(r"# \S+ E\S+ (.*)", line)[1]
            tones = [c for c in e if c in TONES]
            if not tones:
                named[name] = all[without(e, STYLE)] = (group, e, [])
                continue
            # A pair with two tones is written as two people. The emoji it belongs to is another one: the name tells.
            of = all.get(without(e, TONES + STYLE)) or named[name.split(":")[0]]
            of[2].append((len(set(tones)) > 1, len(of[2]), e))
    return [(g, e, [t for _, _, t in sorted(tones)]) for g, e, tones in all.values()]


def main(languages):
    unicode = fetch(EMOJI).decode()
    version = re.search(r"# Version: (\S+)", unicode)[1]
    archive = zipfile.ZipFile(io.BytesIO(fetch(CLDR)))
    read = lambda path, tag: ET.fromstring(archive.read(f"common/{path}.xml")).iter(tag)
    said = []
    for l in languages:
        names, words = {}, collections.defaultdict(list)
        for kind in "annotations", "annotationsDerived":
            for a in read(f"{kind}/{l}", "annotation"):
                if a.get("type") == "tts":
                    names[a.get("cp")] = seen(a.text)
                else:
                    words[a.get("cp")].append(a.text)
        # A flag is called "flag: Türkiye". The code and the other names of a country are what people type as well.
        for t in read(f"main/{l}", "territory"):
            if re.fullmatch("[A-Z]{2}", t.get("type")):
                words["".join(chr(ord(c) - ord("A") + 0x1F1E6) for c in t.get("type"))] += [t.get("type"), t.text]
        said.append((names, words))

    lines, last = [], ""
    for group, e, tones in emoji(unicode):
        key = without(e, STYLE)
        names = list(dict.fromkeys(names[key] for names, _ in said if key in names))
        words = {}
        for _, w in said:
            for t in tokens(" ".join(w[key])):
                words.setdefault(folded(t), t)
        # A word that another one begins with finds nothing more.
        has = [folded(t) for n in names for t in tokens(n)]
        words = [t for f, t in words.items() if not any(o.startswith(f) for o in has) and not any(o != f and o.startswith(f) for o in words)]
        lines.append("\t".join([e, "|".join(names), " ".join(words), "" if group == last else group, " ".join(tones)]).rstrip("\t"))
        last = group

    text = "\n".join(lines) + "\n"
    if len(text.encode()) > 1 << 20 or any(len(f.encode()) > 1000 for l in lines for f in l.split("\t")):
        sys.exit("Too many languages: Yobu takes 1 MB, and 1,000 bytes for all names of an emoji and for all its words.")

    called = {t.get("type"): t.text for t in read("main/en", "language") if not t.get("alt")}
    spoken = [called[l.split("_")[0]] for l in languages]
    about = {"yobu": 1, "id": "emoji", "name": "Emoji", "by": "Yobu", "version": f"{version}.0",
             "about": f"The emoji of Unicode {version}, found by their names in {' and '.join(filter(None, [', '.join(spoken[:-1]), spoken[-1]]))}.",
             "list": "items.tsv"}
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "plugin.json").write_text(json.dumps(about, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    (OUT / "items.tsv").write_text(text, encoding="utf-8")
    print(f"{len(lines)} emoji, {len(text.encode())} bytes")


if len(sys.argv) < 2:
    sys.exit(__doc__)
main(sys.argv[1:])
