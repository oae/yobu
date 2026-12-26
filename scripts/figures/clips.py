"""Made-up clips for scripts/figures.sh: a history of 1000 and one of 4,258 with 206 MB. The same ones every time."""
import io, os, random, subprocess

TEXT = "text/plain;charset=utf-8"
WORDS = ("lighthouse harbour lens tripod ferry morning notes invoice kettle garden window river signal paper copper violet engine marble "
         "cedar basket anchor meadow pencil lantern copy clip shelf search budget train ticket bridge winter sugar orange velvet").split()
CODE = [
    "def {a}_{b}(items):\n    total = 0\n    for item in items:\n        total += item.{a}\n    return total\n",
    "fn {a}_{b}(items: &[u32]) -> u32 {{\n    let mut total = 0;\n    for item in items {{ total += item; }}\n    total\n}}\n",
    "export async function {a}{b}(url) {{\n  const response = await fetch(url);\n  if (!response.ok) throw new Error('{a}');\n  return response.json();\n}}\n",
    "SELECT {a}, {b} FROM clips WHERE {a} > 10 ORDER BY {b} DESC;\nCREATE TABLE {b} (id INTEGER PRIMARY KEY, {a} TEXT NOT NULL);\n",
]


# The README's history was filled by several programs at once, so its clips had changed places: by so many, "d" is none.
# It decides which pictures a search shows, and so when it looks finished.
PLACES = (
    "gddafccddgcccgcccdeceebdfccdddffbbdddddfccdecdececfccdddfcebddffbbfcebddddddddddddfccddfcfbcececdddddfccdefbcdgcccdddddfccddecdddddddddddfccddddddeebd"
    "dddddfccddececdddddfcebffbbeceebfccdecdddfcebececdecdefbcdecdddfccdddecdddddddfcebdfccdececfgbfabdddffcadhccccgcccdddfccdddfccddgecadfccddecfccdecdddd"
    "decdfccecdecddddddddfccecddddddfccdecfcebdddfccddecdecdecfcfbcdecddddecddgcccdddecddddecddddfccfccddecddgcccdddddddddddddddddddddecdecfccdgcccdecddddd"
    "ddddfdbdecdddddddddddddddecdddddddddecdddddddddfccdddecfccececddecddddddfcebecddeebddecdddfccddddddececdeebecddfccecfdeaddddddddfcebddffbbddddddfccddd"
    "dgcdbddddddfccffbbecddecddddddddddfccddfdeaecfccecdddddddfccdecddecdecdddecdddddddddececdfccefbcdddddddgdbcdefbcdddddddecdeebddecdddddfccddecddgcccddd"
    "ddddfccdecfccecececfccddecddecdddecdfccececdddecddddfccecffbbecdgcccddecddecdddecdecfccecddecddddddddecdddddecdddddecdddddddddddddfccddgebbdecddddddfc"
    "cddgcdbececdecdddecddececdddecdecddecdddddddddecddddddddececdecdecddddddfccdddecdecddddddddddecddecd"
)


def small():
    """Texts, code, links, colours, emoji and about 45 pictures of a few words."""
    r, out = random.Random(7), []
    say = lambda n: " ".join(r.choice(WORDS) for _ in range(n))
    for i in range(1000):
        k = r.random()
        if k < .60:
            text = f"{say(r.randint(3, 60))} {i}"
        elif k < .77:
            text = r.choice(CODE).format(a=r.choice(WORDS), b=f"{r.choice(WORDS)}{i}")
        elif k < .88:
            text = f"https://{r.choice(WORDS)}.example/{r.choice(WORDS)}/{r.choice(WORDS)}?n={i}"
        elif k < .93:
            text = f"#{r.randrange(1 << 24):06x}"
        elif k < .96:
            text = "\U0001F680" * (i % 7 + 1) + chr(0x1F600 + i % 60)
        else:
            subprocess.run(["pango-view", "--no-display", f"--font=Sans {r.randint(24, 60)}", "--margin=60",
                            f"--background=#{r.randrange(1 << 24) | 0x808080:06x}", "--foreground=#102030",
                            f"--text={say(3)}\n{say(3)}\n{say(2)} {i}", "--output=/tmp/p.png"], stderr=subprocess.DEVNULL, check=True)
            out.append(("image/png", open("/tmp/p.png", "rb").read()))
            continue
        out.append((TEXT, text.encode()))
    return [out[i + ord(c) - ord("d")] for i, c in enumerate(PLACES)]


def noise(seed, wide, high):
    """A picture that no format makes small."""
    import numpy
    from PIL import Image
    b = io.BytesIO()
    Image.fromarray(numpy.random.default_rng(seed).integers(0, 255, (high, wide, 3), numpy.uint8)).save(b, "PNG", compress_level=1)
    return b.getvalue()


def shot(i):
    """A screenshot with eight lines of text over a noisy part of 2 to 5 MB."""
    import numpy
    from PIL import Image, ImageDraw, ImageFont
    q, g = random.Random(i), numpy.random.default_rng(i)
    a, high = numpy.full((1440, 2560, 3), 235, numpy.uint8), q.randint(300, 640)
    a[-high:] = g.integers(0, 255, (high, 2560, 3), numpy.uint8)
    im = Image.fromarray(a)
    d, font = ImageDraw.Draw(im), "/usr/share/fonts/TTF/DejaVuSans.ttf"
    font = ImageFont.truetype(font, 40) if os.path.exists(font) else ImageFont.load_default(40)
    for k in range(8):
        d.text((60, 40 + k * 80), " ".join(q.choice(MANY) for _ in range(6)), fill=(10, 20, 40), font=font)
    b = io.BytesIO()
    im.save(b, "PNG", compress_level=1)
    return "image/png", b.getvalue()


BIG = random.Random(11)
MANY = WORDS + ["".join(BIG.choice("bcdfglmnprst") + BIG.choice("aeiou") for _ in range(BIG.randint(2, 5))) for _ in range(3000)]


def big(pictures=58, texts=4200):
    """Texts of many different words, code and links, and screenshots, most of them among the newest 260."""
    r, out = BIG, []
    say = lambda n: " ".join(r.choice(MANY) for _ in range(n))
    for i in range(texts):
        k = r.random()
        if k < .75:
            text = f"{say(r.randint(3, 250) if r.random() < .4 else r.randint(3, 40))} {i}"
        elif k < .88:
            text = CODE[1].format(a=r.choice(MANY), b=f"{r.choice(MANY)}{i}")
        else:
            text = f"https://{r.choice(MANY)}.example/{r.choice(MANY)}/{r.choice(MANY)}?n={i}"
        out.append((TEXT, text.encode()))
    end = 260
    for n in range(pictures):
        out.insert(len(out) - end + int((n + .5) * end / pictures) if n < pictures - 1 else len(out) - 2, shot(n))
    return out
