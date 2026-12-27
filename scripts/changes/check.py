#!/usr/bin/env python3
"""Works out for random pairs of texts what the line of changes may say, in another way than pkg/base does it.

    scripts/changes/check.py [SEED] [PAIRS]      pairs of each of the six kinds, 20000 by default

Outside of the places both texts have to be the same, byte for byte. Every sentence that claims a proof has to be true,
and is said whenever it is. Every new link has to be named by where a browser goes with it. The list of characters that
cannot be seen is compared with the tables of perl. Everything is made up. Needs blood and perl; builds in build/changes.
"""
import json
import os
import random
import re
import shutil
import subprocess
import sys
import time
from collections import Counter
from pathlib import Path
from urllib.parse import unquote

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
WORK = ROOT / "build/changes"
BLANK = " \n\t\r"
NO_BLANKS = dict.fromkeys(map(ord, BLANK))


def build():
    shutil.rmtree(WORK / "pkg", ignore_errors=True)
    shutil.copytree(ROOT / "pkg/base", WORK / "pkg/base", ignore=shutil.ignore_patterns("*_tests.blood"))
    (WORK / "pkg/say").mkdir()
    shutil.copy(HERE / "say.blood", WORK / "pkg/say/main.blood")
    (WORK / "pkg/say/package.blood").write_text('Package { name: "say", entry: "say.main" }\n')
    for name in ("workspace.blood", "package.lock"):
        shutil.copy(ROOT / name, WORK)
    env = dict(os.environ, BLOOD_QUERY_V2_COLD="1", BLOOD_TOOLCHAIN_AUTO="0", PATH=f"{Path.home()}/.blood/bin:{os.environ['PATH']}")
    subprocess.run(["blood", "build", "say.main", "-o", "say"], cwd=WORK, env=env, check=True)


def ask(pairs):
    out = []
    name = WORK / f"pairs-{os.getpid()}.json"
    for k in range(0, len(pairs), 5000):
        some = pairs[k:k + 5000]
        name.write_text(json.dumps([dict(a=a, b=b) for a, b in some]))
        r = subprocess.run([WORK / "say", name], capture_output=True, text=True)
        said = [json.loads(line) for line in r.stdout.split("\n") if line]
        if r.returncode or len(said) != len(some):
            sys.exit(f"the program ended with {r.returncode} at pair {k + len(said)}")
        out += said
    name.unlink()
    return out


bad, seen = Counter(), Counter()


def wrong(what, *more):
    bad[what] += 1
    if bad[what] < 4:
        print("WRONG:", what, *map(ascii, more))


# ---- everything outside of the places is the same, byte for byte
def sound(a, b, places):
    a, b = a.encode(), b.encode()
    i = j = 0
    cut = lambda t, k: k == len(t) or t[k] & 0xC0 != 0x80
    for k in range(0, len(places), 4):
        x, x2, y, y2 = places[k:k + 4]
        if not (i <= x <= x2 <= len(a) and j <= y <= y2 <= len(b)) or a[x:x2] == b[y:y2]:
            return "a place without a change"
        if a[i:x] != b[j:y]:
            return "a change outside of the places"
        if not (cut(a, x) and cut(a, x2) and cut(b, y) and cut(b, y2)):
            return "half a character"
        i, j = x2, y2
    return "" if a[i:] == b[j:] else "a change after the places"


# ---- the four sentences
TOKEN = re.compile(r'"(?:[^"\\\x00-\x1f]|\\.)*"|-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?|true|false|null|[{}\[\]:,]')


def refuse(name):
    raise ValueError(name)


def tokens(text):
    try:
        json.loads(text, parse_constant=refuse)
    except (ValueError, RecursionError):
        return None
    return TOKEN.findall(text) if text.strip(BLANK)[:1] in ("{", "[") else None


def same_json(a, b):
    return tokens(a) is not None and tokens(a) == tokens(b)


def same_lines(a, b):
    x, y = ([line for line in t[:-1 if t.endswith("\n") else None].split("\n")] if t else [] for t in (a, b))
    had, has = Counter(x), Counter(y)
    if len(y) < 2 or set(had) != set(has) or any(has[k] > had[k] for k in has):
        return False
    rest = iter(x)
    return not all(line in rest for line in y)  # in the old order the places say more


def host(s):
    m = re.fullmatch(r"https?://([^/?#\\\x00-\x20\x7f]*)(?:[/?#\\][^\x00-\x20\x7f]*)?", s, re.I)
    if not m:
        return None
    name = m[1].rsplit("@", 1)[-1]
    if name.startswith("["):
        m = re.fullmatch(r"(\[[^\]]{2,}\])(:\d{0,5})?", name)
    else:
        m = re.fullmatch(r"([^%<>\[\]^|:\"`{}]+)(:\d{0,5})?", name)
    return m and m[1].lower()


def another_host(a, b):
    x, y = host(a.strip(BLANK)), host(b.strip(BLANK))
    return bool(x and y and x != y)


def same_path(a, b):
    a, b = a.strip(BLANK), b.strip(BLANK)
    if a == b or not host(a) or not host(b):
        return False
    (x, q, f), (y, r, g) = (re.fullmatch(r"([^?#]*)(\?[^#]*)?(#.*)?", s, re.S).groups(default="") for s in (a, b))
    if x != y or re.search(r"[@\\%]|[^\x21-\x7e]", x) or g not in ("", f):
        return False
    q, r = (s[1:].split("&") if len(s) > 1 else [] for s in (q, r))
    rest = iter(q)
    return all(part in rest for part in r) and (len(r) < len(q) or f != g)


SENTENCES = {"Same JSON": same_json, "Same lines in another order": same_lines, "Same host and path": same_path, "Leads to another host": another_host}

# ---- where the links of a text lead: what stands behind the last `@`, with `%2e` read and without tabs and line breaks
LINK = re.compile(r"https?://([^/?#\\\x00-\x20\x7f]*(?:[\t\r\n]+[.\-_:@%][^/?#\\\x00-\x20\x7f]*)*)", re.I)
NAME = re.compile(r"(\[[0-9a-f:.]{2,}\]|[^%<>\[\]^|:\"`{}/\\?#@\x00-\x20\x7f]+)(?::\d{0,5})?")


def leads(t):
    for k in re.finditer("https?://", t, re.I):
        whole = LINK.match(t, k.start())[1]
        first, *more = re.split(r"[\t\r\n]+", whole)
        # A piece behind a break belongs to it when it has a name with a dot.
        for piece in more:
            if not re.match(r"[\w\-.]*(?<!\.)\.[\w\-]", unquote(piece).rsplit("@", 1)[-1]):
                break
            first += piece
        name = NAME.fullmatch(unquote(first).rsplit("@", 1)[-1].lower())
        name = name and name[1].rstrip(".")
        if name and (name[0] == "[" or re.fullmatch(r"[\w\-\x80-\U0010ffff]+", name.rsplit(".", 1)[-1])) and (len(name) <= 253 or not name.isascii()):
            yield name


def hosts(a, b, o):
    had = unquote(re.sub(r"[\t\r\n]", "", a)).lower()
    for name in leads(b):
        seen["new hosts"] += name not in had
        if name not in had and name not in o["hosts"] and len(o["hosts"]) < 17:
            wrong("a new link that nobody names", a, b, name, o["hosts"])
    text = unquote(re.sub(r"[\t\r\n]", "", b)).lower()
    for name in o["hosts"]:
        if name not in text or name in set(leads(a)):
            wrong("a host that is not new", a, b, name)
        # Of a long one the end; a blank or something unseen in it has a sign.
        if not re.search(r"[^\x21-\x7e]", name) and len(o["hosts"]) < 17 and f"{name[-32:]}”" not in o["line"]:
            wrong("a new host that the line does not name", a, b, name, o["line"])


# ---- the door
TABLES = r"for $c (0..0x10ffff) { next if $c == 32 || $c >= 0xd800 && $c < 0xe000; $_ = chr $c; print qq($c\n) if /\p{DI}|\p{Cc}|\p{Co}|\p{Z}/ }"
NO_INK = {0x2800, 0x11D45, 0x11D97, *range(0xFFF9, 0xFFFC), *range(0x13430, 0x13440), 0x13441, 0x13442, 0x16FE4, 0x1D159, *range(0xE0000, 0x110000)}
UNSEEN = NO_INK | set(map(int, subprocess.run(["perl", "-e", TABLES], capture_output=True, check=True).stdout.split()))
TURNING = {0x61C, 0x200E, 0x200F, *range(0x202A, 0x202F), *range(0x2066, 0x206A)}


def unseen(s):
    return Counter(c for c in map(ord, re.sub("\r\n|\n|\t", "", s)) if c in UNSEEN)


def door(a, b, hosts):
    if all(c == " " or ord(c) in UNSEEN for c in b):
        return "The answer is empty."
    had, has = unseen(a), unseen(b)
    if set(has) & TURNING:
        return "The answer has characters that turn the direction of writing."
    if has - had:
        return "The answer has new characters that cannot be seen."
    return "The answer has too many new links." if len(hosts) > 16 else ""


def the_list():
    every = [c for c in range(0x110000) if not 0xD800 <= c < 0xE000 and c not in (9, 10)]
    for part, n in ((UNSEEN - {9, 10}, len(UNSEEN) - 2), (set(every) - UNSEEN, 0)):
        said = ask([("", "".join(map(chr, sorted(part))))])[0]
        if said["unseen"] != n:
            wrong("the list of characters that cannot be seen", said["unseen"], n)


def judge(kind, pairs):
    for (a, b), o in zip(pairs, ask(pairs)):
        seen[kind] += 1
        why = sound(a, b, o["places"])
        if why:
            wrong(why, a, b, o)
        if (o["text"] == "Nothing changed") != (a == b):
            wrong("nothing changed", a, b, o["line"])
        for words, test in SENTENCES.items():
            said, true = words in o["text"], a != b and test(a, b)
            seen[words] += said
            if said and not true:
                wrong(words + ", but that is not so", a, b, o["line"])
            # Where only blanks are different, or the host too, another sentence says it better.
            if true and not said and not (test is same_lines and (another_host(a, b) or a.translate(NO_BLANKS) == b.translate(NO_BLANKS))):
                wrong(words + ", and nothing says so", a, b, o["line"])
        hosts(a, b, o)
        if o["unseen"] != unseen(b).total():
            wrong("the number of characters that cannot be seen", b, o["unseen"])
        if o["refused"] != door(a, b, o["hosts"]):
            wrong("the door", a, b, o["refused"])
        seen["refused by the door"] += o["refused"] != ""


# ---- the pairs
def value(depth=0):
    k = random.random()
    if depth < 3 and k < .3:
        return {random.choice(["a", "b c", "n", "", 'q"', "\\"]): value(depth + 1) for _ in range(random.randrange(4))}
    if depth < 3 and k < .5:
        return [value(depth + 1) for _ in range(random.randrange(4))]
    return random.choice([0, -1, 12.5, 1e30, "x y", "  ", "a\nb", '"', "ş", "\\", '\\"', True, False, None, "12 3"])


def scratch(s, n, signs=' \n\t\r "\\01e.,:{}[]-+anş\u00a0\ufeff'):
    for _ in range(n):
        i, k, c = random.randrange(len(s) + 1), random.random(), random.choice(signs)
        s = s[:i] + c + s[i:] if k < .6 else s[:i] + s[i + 1:] if k < .8 else s[:i] + c + s[i + 1:]
    return s


def jsons():
    v = {"r": value()} if random.random() < .5 else [value(), value()]
    a = json.dumps(v, ensure_ascii=random.random() < .5, indent=random.choice([None, 1, 2]))
    b = json.dumps(json.loads(a), ensure_ascii=random.random() < .5, indent=random.choice([None, 1, 4, "\t"])) if random.random() < .5 else a
    return scratch(a, random.choice([0, 0, 0, 1])), scratch(b, random.choice([0, 1, 1, 2]))


HOSTS = ["example.com", "evil.test", "EXAMPLE.com", "user@example.com", "example.com:8080", "ex%61mple.com", "ex\u0430mple.com", "[::1]", "example.com.", "a:b@evil.test", "a(b.test"]
PARTS = ["id=7", "id=8", "utm_source=x", "v=abc", "a", "", "next=https://evil.test/", "x=@evil.test", "y=\\\\evil.test"]


def link():
    s = random.choice(["https://", "https://", "http://", "HTTPS://"]) + random.choice(HOSTS) + random.choice(["", "/", "/a/b", "/@evil.test", "\\evil.test", "/a?", "/a b"])
    q = [random.choice(PARTS) for _ in range(random.randrange(4))]
    return s + ("?" + "&".join(q) if q else "") + random.choice(["", "", "#top", "#@evil.test"])


def links():
    a, k = link(), random.random()
    if k < .45 and "?" in a:
        head, _, q = a.partition("?")
        q, _, f = q.partition("#")
        q = [x for x in q.split("&") if random.random() < .6]
        b = head + ("?" + "&".join(q) if q else "") + ("#" + f if f and random.random() < .5 else "")
    else:
        b = scratch(a, 1, "@/\\?#%.\t:&") if k < .8 else link()
    return a + random.choice(["", "", "", "\n", " "]), b


WORDS_AT = ["old.test", "github.com", "evil.test", "a.b-c.test", "x", "ev%69l.test", "github.com%2eevil.test", "github.com%252eevil.test", "me@evil.test", "me%40old.test:pw@evil.test", "[2001:db8::1]", "caf%C3%A9.test", "ev\u0456l.test", "a!b.test", "a.test%s", "h%d.test", "G\u0130THUB.com"]
BEHIND = ["", "/", "/a", "?q", "#x", ")", "),", ".", ",", ":80", ":", "\"", "'>", "\t.evil.test", "\n@evil.test", "\r\n-x.evil.test", "\n- b.test", "\tb.test", "\n---", "\n%2eb.test", "%", "\\@b.test", ",https://b.test", "|x"]


def named():
    def some(n):
        return " ".join(random.choice(["see", "1", "https://", "HTTP://", "(https://", "xhttp://", "https:/"]) + random.choice(WORDS_AT).replace("%d", str(random.randrange(40))) + random.choice(BEHIND) for _ in range(n))
    a = some(random.randrange(4))
    return a, random.choice([a + " ", ""]) + some(random.randrange(1, 30 if random.random() < .1 else 5))


def lines():
    x = [random.choice(["a", "b", "c", "a ", "", "ab", "b\r"]) for _ in range(random.randrange(1, 8))]
    y = random.sample(x, len(x))
    if random.random() < .4:
        y = sorted(set(y))
    a, b = ("\n".join(t) + random.choice(["", "", "\n"]) for t in (x, y))
    return a, scratch(b, random.choice([0, 0, 1]), "abc \n")


RANGES = [(0, 0x7F), (0x80, 0x24F), (0x300, 0x36F), (0x590, 0x8FF), (0x2000, 0x206F), (0x1F300, 0x1FAFF), (0xE000, 0xE0FF), (0xFE00, 0xFFFF), (0xE0000, 0xE01FF), (0x10FFF0, 0x10FFFF)]


def junk(n):
    return "".join(chr(random.randint(*random.choice(RANGES))) if random.random() < .5 else random.choice('{}[]":,\\ \n\t\r/@?#&=ab10https://') for _ in range(n))


def anything():
    a = random.choice(["", "https://", "{", " "]) + junk(random.randrange(40))
    if random.random() < .2:
        return a, junk(random.randrange(40))
    s = list(a)
    for _ in range(random.randrange(6)):
        i, j, k = random.randrange(len(s) + 1), random.randrange(len(s) + 1), random.randrange(4)
        if k == 0:
            s[i:i + random.randrange(5)] = []
        elif k == 1:
            s[i:i] = junk(random.randrange(6))
        elif k == 2:
            s[i:i + 1] = junk(1)
        else:
            s[i:i + 3], s[j:j + 3] = s[j:j + 3], s[i:i + 3]
    return a, "".join(s)


WORDS = "the old man and sea 12 not İstanbul şık кот 1250 -a rm / . a=b x\n  \t if(ok) { pay(); }\n".split(" ")


def prose():
    x = random.choices(WORDS, k=random.randrange(1, 400 if random.random() < .1 else 30))
    y = x[:]
    for _ in range(random.randrange(5)):
        i, k = random.randrange(len(y) + 1), random.randrange(5)
        if k == 0:
            y[i:i + random.randrange(30)] = []
        elif k == 1:
            y[i:i] = random.choices(WORDS, k=random.randrange(30))
        elif k == 2:
            y[i:i + 1] = [random.choice(WORDS).upper()]
        elif k == 3:
            y[i:i + 3] = [w.capitalize() for w in y[i:i + 3]]
        else:
            y[i:i + 2] = ["".join(y[i:i + 2])]
    return " ".join(x), random.choice([" ", " ", "  ", "\n"]).join(y)


def main():
    random.seed(int(sys.argv[1]) if len(sys.argv) > 1 else 1)
    n = int(sys.argv[2]) if len(sys.argv) > 2 else 20000
    build()
    start = time.time()
    the_list()
    for make in (jsons, links, named, lines, anything, prose):
        judge(make.__name__, [make() for _ in range(n)])
    print(*(f"{k}: {v}" for k, v in seen.items()), f"{time.time() - start:.0f} s", sep="\n")
    print("wrong:", dict(bad) or "nothing")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()
