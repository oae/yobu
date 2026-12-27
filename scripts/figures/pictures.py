"""Pictures of known text for scripts/figures.sh: 36 in many layouts and ten 4K screenshots, the ones the README was written
with, and a 4K screen full of small letters. Inside the sandbox it gives them to the lens, one picture to each, in the place of the daemon."""
import json, os, random, shutil, socket, subprocess, sys, time
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import calm

FONTS = "/usr/share/fonts/"
F = dict(ui="cantarell/Cantarell-VF.otf", lib="liberation/LiberationSans-Regular.ttf", ser="liberation/LiberationSerif-Regular.ttf", mono="liberation/LiberationMono-Regular.ttf",
         ubu="ubuntu/Ubuntu-R.ttf", rob="TTF/RobotoCondensed-Regular.ttf", dj="TTF/DejaVuSansMono.ttf",
         sans="noto/NotoSans-Regular.ttf", bold="noto/NotoSans-Bold.ttf", serif="noto/NotoSerif-Regular.ttf", code="TTF/JetBrainsMonoNerdFont-Regular.ttf")
W = ("invoice server deploy cluster weekly sprint design backlog payment total subtotal customer region Berlin Ankara London status active pending closed review merged branch commit "
     "latency memory cache storage network request response timeout header cookie session token project deadline agenda minutes action owner priority medium high low budget forecast "
     "revenue margin quarter annual report summary chapter figure table appendix fazla ödeme müşteri toplantı bugün yarın teşekkürler görüşürüz merhaba nasılsın déjà étude über schön mañana niño").split()
V = ("lighthouse harbour lens tripod ferry morning notes invoice kettle garden window river signal paper copper violet engine marble cedar basket anchor meadow pencil lantern copy clip "
     "shelf search budget train ticket bridge winter sugar orange velvet Çeşme İzmir şeker güneş çağrı naïve façade crème über Straße año").split()
CODE = ["fn draw(mut a: App, w: f64) -> bool {", "    let total = items.len() * 4;", "    if total > 1024 { return false }", "    for i in 0..total { a.push(i) }",
        "SELECT id, title FROM clips WHERE kind = 'image';", "const limit = Math.min(count, 48);", "git commit -m \"fix: open the shelf sooner\"", "export PATH=/usr/local/bin:$PATH",
        "error[E0308]: mismatched types", "https://example.com/docs/page?id=4821#top", "2026-12-25 03:14:07 INFO 1,204 items kept", "printf(\"%d of %d\\n\", done, all);"]


def missing():
    return [f for f in F.values() if not os.path.exists(FONTS + f)]


def font(name, size):
    from PIL import ImageFont
    return ImageFont.truetype(FONTS + F[name], size)


def canvas(w, h, colour):
    from PIL import Image, ImageDraw
    im = Image.new("RGB", (w, h), colour)
    return im, ImageDraw.Draw(im)


def words(r, a, b):
    return " ".join(r.choice(W) for _ in range(r.randint(a, b)))


# The order of the random choices makes the pictures what they are: do not change it.
def dense(i):
    """Prose or code with little room between the lines."""
    r = random.Random(500 + i)
    n, s = r.choice([12, 14, 16, 20, 26]), r.choice([1.15, 1.2, 1.3])
    w, h = r.choice([(900, 700), (1400, 900), (700, 1000)])
    bg, fg = ((24, 24, 37), (205, 214, 244)) if r.random() < .5 else ((255, 255, 255), (30, 30, 30))
    im, d = canvas(w, h, bg)
    g, y, t = font(r.choice(["ui", "lib", "ser", "mono", "dj"]), n), n, []
    while y + n * 2 < h and len(t) < 55:
        l = words(r, 3, 14)
        while d.textlength(l, font=g) > w - 3 * n:
            l = l.rsplit(" ", 1)[0]
        d.text((n * 1.4, y), l, fill=fg, font=g)
        t.append(l)
        y += int(n * s) + 1
    return im, t, i % 4 == 3


def table(i):
    """Wide gaps between columns; each cell is a line of its own."""
    r = random.Random(600 + i)
    n, cols, w = r.choice([13, 15, 18, 24]), r.randint(3, 6), r.choice([1000, 1500, 2200])
    rows = min(r.randint(6, 14), 60 // cols)
    rh = int(n * r.choice([1.8, 2.2]))
    im, d = canvas(w, (rows + 2) * rh, (252, 252, 252))
    g, t = font(r.choice(["ui", "lib", "ubu", "rob"]), n), []
    for y in range(rows):
        if y % 2:
            d.rectangle((0, y * rh + rh // 2, w, (y + 1) * rh + rh // 2), fill=(238, 241, 246))
        for c in range(cols):
            l = r.choice([lambda: words(r, 1, 2), lambda: f"{r.randint(1, 9999)}.{r.randint(0, 99):02d}", lambda: f"{r.randint(1, 28):02d}.{r.randint(1, 12):02d}.2026"])()
            if d.textlength(l, font=g) > w // cols - 2 * n:
                l = l.split(" ")[0]
            d.text((c * w // cols + n, y * rh + rh // 2 + (rh - n) // 2 - 2), l, fill=(20, 20, 24), font=g)
            t.append(l)
    return im, t, False


def slide(i):
    """Very large words with small ones under them."""
    r = random.Random(700 + i)
    w, h = r.choice([(1600, 900), (1920, 1080), (1080, 1350)])
    a = [r.randrange(256) for _ in range(3)]
    im, d = canvas(w, h, tuple(a))
    fg, t, y = (250, 250, 250) if sum(a) < 380 else (12, 12, 12), [], h // 10
    for n, k in (h // 7, 2), (h // 11, 2), (h // 24, 3), (h // 40, 4):
        g = font(r.choice(["ui", "lib", "ser", "rob"]), n)
        for _ in range(k):
            l = words(r, 1, 3) if n > h // 12 else words(r, 4, 10)
            while d.textlength(l, font=g) > w - h // 6 and " " in l:
                l = l.rsplit(" ", 1)[0]
            if y + n * 1.3 > h or d.textlength(l, font=g) > w - h // 12:
                continue
            d.text((h // 12, y), l, fill=fg, font=g)
            t.append(l)
            y += int(n * 1.3)
    return im, t, i % 2 == 1


def term(i):
    """A terminal: short and long lines close together."""
    r = random.Random(800 + i)
    n = r.choice([13, 15, 17, 28])
    g = font(r.choice(["mono", "dj"]), n)
    w, h = (1700, 1000) if n < 20 else (3200, 1800)
    im, d = canvas(w, h, (18, 18, 24))
    t, y = [], n
    while y + 2 * n < h and len(t) < 50:
        l = r.choice([lambda: f"$ git log --oneline -{r.randint(2, 30)}", lambda: f"{r.randrange(16 ** 7):07x} fix({r.choice(W)}): {words(r, 2, 8)}",
                      lambda: f"drwxr-xr-x {r.randint(1, 9)} user user {r.randint(100, 99999)} Dec {r.randint(1, 28)} {r.randint(10, 23)}:{r.randint(10, 59)} {r.choice(W)}",
                      lambda: words(r, 1, 2), lambda: f"error: could not open {r.choice(W)}/{r.choice(W)}.toml ({r.randint(1, 99)})"])()
        d.text((n, y), l, fill=r.choice([(220, 220, 230), (140, 200, 140), (230, 160, 120)]), font=g)
        t.append(l)
        y += int(n * 1.25) + 1
    return im, t, False


def fade(r, w, h):
    import numpy
    from PIL import Image
    a, b = [r.randrange(256) for _ in range(3)], [r.randrange(256) for _ in range(3)]
    t = (numpy.add.outer(numpy.arange(h), numpy.arange(w)) / (w + h - 2))[..., None]
    return Image.fromarray((numpy.array(a) * (1 - t) + numpy.array(b) * t).astype("u1"))


def screenshot(i, w=3840, h=2160, k=2):
    """A 4K desktop at scale 2: a bar and two windows of text or code."""
    from PIL import ImageDraw
    r = random.Random(100 + i)
    dark = r.random() < .5
    im = fade(r, w, h)
    d, bar = ImageDraw.Draw(im), 36 * k
    d.rectangle((0, 0, w, bar), fill=(24, 24, 32))
    f, clock = font("sans", 15 * k), "Fri 25 Dec 03:14"
    d.text((16 * k, 7 * k), "Files  Edit  View  Window", fill="white", font=f)
    d.text((w - 16 * k - d.textlength(clock, font=f), 7 * k), clock, fill="white", font=f)
    t, cols = ["Files  Edit  View  Window", clock], max(1, w // (960 * k))
    cw = (w - (cols + 1) * 24 * k) // cols
    for i in range(cols):
        x, y, b = 24 * k + i * (cw + 24 * k), bar + 24 * k, h - 24 * k
        bg, fg = ((30, 30, 46), (205, 214, 244)) if dark ^ (i % 2 == 1) else ((250, 250, 250), (32, 32, 36))
        d.rounded_rectangle((x, y, x + cw, b), 12 * k, fill=bg)
        d.rectangle((x + 12 * k, y + 40 * k, x + cw - 12 * k, y + 41 * k), fill=(128, 128, 128))
        title = " ".join(r.choice(V) for _ in range(3))
        d.text((x + 20 * k, y + 8 * k), title, fill=fg, font=font("bold", 18 * k))
        t.append(title)
        y += 56 * k
        mono = r.random() < .5
        f = font("code" if mono else r.choice(["sans", "serif"]), r.choice([15, 16, 18]) * k)
        lh = int(f.size * 1.75)
        if not mono and r.random() < .7:
            im.paste(fade(r, cw - 40 * k, 150 * k), (x + 20 * k, y))
            y += 170 * k
        while y + lh < b - 10 * k and len(t) < 60:
            l = r.choice(CODE) if mono else ""
            while not mono:
                n = (l + " " + r.choice(V)).strip()
                if d.textlength(n, font=f) > cw - 40 * k or len(n) > 90:
                    break
                l = n
            if d.textlength(l, font=f) <= cw - 40 * k:
                d.text((x + 20 * k, y), l, fill=fg, font=f)
                t.append(l.strip())
            y += lh + (lh // 2 if r.random() < .15 else 0)
    return im, t, False


def full(i, w=3840, h=2160, n=16):
    """A 4K screen full of small letters: three windows of prose or code, five times as much as in the screenshots."""
    r = random.Random(900 + i)
    im, d = canvas(w, h, (24, 25, 38))
    t, cw = [], (w - 40) // 3
    for c in range(3):
        x, code = 10 + c * (cw + 10), c != 1
        bg, fg = ((36, 39, 58), (202, 211, 245)) if (c + i) % 2 else ((252, 252, 253), (28, 30, 36))
        d.rounded_rectangle((x, 10, x + cw, h - 10), 10, fill=bg)
        g = font("code" if code else "sans", n)
        for y in range(10 + n, h - 10 - 2 * n, n * 4 // 3):
            l, most = r.choice(CODE).strip() if code and r.random() < .5 else r.choice(V), r.randint(cw // 8, cw * 5 // 8)
            while d.textlength(more := l + " " + r.choice(V), font=g) < most:
                l = more
            d.text((x + n, y), l, fill=fg, font=g)
            t.append(l)
    return im, t, False


def one(job):
    folder, kind, i = job
    im, t, lossy = {"dense": dense, "table": table, "slide": slide, "term": term, "4k": screenshot, "full": full}[kind](i)
    name = f"{kind}_{i}." + ("jpg" if lossy else "png")
    im.save(f"{folder}/{name}", **({"quality": 82} if lossy else {}))
    return name, t


def make(folder):
    """The pictures, and what is written in them as truth.json."""
    os.makedirs(folder)
    jobs = [(folder, kind, i) for kind, n in [("4k", 10), ("full", 1), ("dense", 10), ("table", 10), ("slide", 8), ("term", 8)] for i in range(n)]
    with ProcessPoolExecutor(8) as pool:
        truth = dict(pool.map(one, jobs))
    json.dump(truth, open(folder + "/truth.json", "w"), ensure_ascii=False)


def distance(a, b):
    p = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        q = [i]
        for j, y in enumerate(b, 1):
            q.append(min(p[j] + 1, q[-1] + 1, p[j - 1] + (x != y)))
        p = q
    return p[-1]


def errors(truth, text):
    """Wrong characters: each line against the one read that is most like it. A line that was not read counts in full."""
    read, got, taken = text.split("\n") if text else [], {}, set()
    for i, t in enumerate(truth):
        j = next((j for j, l in enumerate(read) if l == t and j not in taken), None)
        if j is not None:
            got[i] = 0
            taken.add(j)
    pairs = sorted(((distance(t, l), i, j) for i, t in enumerate(truth) for j, l in enumerate(read) if i not in got and j not in taken
                    and (abs(len(t) - len(l)) < max(len(t), len(l)) * .6 or min(len(t), len(l)) < 4)), key=lambda x: (x[0] / max(len(truth[x[1]]), 1), x[0]))
    for d, i, j in pairs:
        if i not in got and j not in taken and d < len(truth[i]):
            got[i] = d
            taken.add(j)
    return sum(got.get(i, len(t)) for i, t in enumerate(truth)), sum(map(len, truth))


def read(program, picture, tag):
    """One picture through a lens of its own: seconds from handing it over to its answer, and the text."""
    run = f"/tmp/run/{tag}"
    shutil.rmtree(run, True)
    os.makedirs(run + "/yobu", 0o700)
    data, took, text = open(picture, "rb").read(), [], []
    with socket.socket(socket.AF_UNIX) as door:
        door.bind(run + "/yobu/control.sock")
        door.listen(1)
        lens = subprocess.Popen([program + "/yobu-lens", "work"], env={"XDG_RUNTIME_DIR": run, "PATH": "/usr/bin", "HOME": run, "LANG": "C.UTF-8"}, stderr=subprocess.DEVNULL)
        door.settimeout(20)
        line = door.accept()[0]
        line.settimeout(120)
        for request in line.makefile("rb"):
            request = json.loads(request)
            if request["method"] == "job_done":
                took.append(time.monotonic())
                text.append(request["params"].get("ocr_text") or "")
                line.sendall(b'{"ok":true,"data":true,"error":null}\n')
            elif not took:
                took.append(time.monotonic())
                job = {"job": "vision", "id": "1", "revision": 1, "mime": "image/jpeg" if picture.endswith("jpg") else "image/png", "size": len(data), "ocr": True, "objects": True}
                line.sendall(json.dumps({"ok": True, "data": job, "error": None}).encode() + b"\n" + data)
            else:
                line.sendall(b'{"ok":true,"data":null,"error":null}\n')
        lens.wait()
    return took[1] - took[0], text[0]


def right(names, jobs):
    """How many characters of the 36 pictures are read wrongly."""
    truth = json.load(open("/tmp/kept/pictures/truth.json"))
    work = [(name, p) for p in truth if not p.startswith(("4k", "full")) for name in names]
    with ThreadPoolExecutor(jobs) as pool:
        texts = list(pool.map(lambda w: read(f"/tmp/programs/{w[0]}", "/tmp/kept/pictures/" + w[1], "-".join(w))[1], work))
    with ProcessPoolExecutor(jobs) as pool:
        for (name, p), (bad, all_) in zip(work, pool.map(errors, [truth[p] for _, p in work], texts)):
            yield name, "wrong", [bad, all_, p]


def slow(names, rounds):
    """The 4K pictures, one at a time."""
    calm.start(600)
    truth, texts = json.load(open("/tmp/kept/pictures/truth.json")), {}
    for i in range(rounds):
        for k, p in enumerate(sorted(p for p in truth if p.startswith(("4k", "full")))):
            for name in names if (i + k) % 2 == 0 else names[::-1]:
                (took, texts[name, p]), hindered = calm.calmly(lambda: read(f"/tmp/programs/{name}", "/tmp/kept/pictures/" + p, "one"))
                what = "reading full" if p.startswith("full") else "reading"
                yield name, what, [took, p]
                yield name, "hindered", [what, hindered]
    # Quick because it did not read them would not be quick.
    with ProcessPoolExecutor() as pool:
        for (name, p), (bad, all_) in zip(texts, pool.map(errors, [truth[p] for _, p in texts], texts.values())):
            yield name, "wrong in 4K", [bad, all_, p]
    yield "", "quickest", calm.quickest()


if __name__ == "__main__":
    what, n = sys.argv[1], int(sys.argv[2])
    with open(f"/tmp/out/{what}.jsonl", "a") as out:
        for found in {"right": right, "slow": slow}[what](os.environ["PROGRAMS"].split(), n):
            print(json.dumps(found), file=out, flush=True)
