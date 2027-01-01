"""The wall of yobu-plug on a Mac, tried from outside with machine code that only wants out (hostile.c with -DMAC) and with the sample.
    plug_mac.py YOBU-PLUG             beside build/test-plugins, which only Linux can make
Everything here is made up."""
import ctypes, json, os, re, struct, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import image

HOST, PLUGINS = os.path.abspath(sys.argv[1]), f"{HERE}/../../build/test-plugins"
OWN = "arm64.img"
NO_WALL, CHANGED, SILENT = 9, 8, 1
checks, wrong = 0, 0


class Rules(ctypes.Structure):
    _fields_ = [("name", ctypes.c_char_p), ("bytes", ctypes.POINTER(ctypes.c_ubyte)), ("n", ctypes.c_size_t)]


def ready_made():
    """What the daemon makes of the rules in rules.h and hands over."""
    text = open(f"{HERE}/../../pkg/daemon/native/rules.h").read()
    text = "".join(re.findall(r'"([^"]*)"', text[text.index("#define YOBU_RULES"):text.index("// Of /usr")]))
    lib = ctypes.CDLL("/usr/lib/libsandbox.1.dylib")
    lib.sandbox_compile_string.restype = ctypes.POINTER(Rules)
    made = lib.sandbox_compile_string(text.encode(), None, ctypes.byref(ctypes.c_char_p()))
    return bytes(made.contents.bytes[:made.contents.n]).hex()


READY = {"RULES": ready_made()}
ENV = READY


def ok(what, good, seen=""):
    global checks, wrong
    checks += 1
    if not good:
        wrong += 1
        print(f"FAILED: {what}\n  {seen}", file=sys.stderr)


def of(plugin):
    path = f"{PLUGINS}/{plugin}/{OWN}"
    return path, image.digest(open(path, "rb").read())


def run(asked, *words, img=None, starter=None):
    command = [HOST, *words, str(starter or os.getpid())]
    # The image is descriptor 3, as the daemon gives it.
    if img:
        command = ["/bin/sh", "-c", 'i=$1; shift; exec "$@" 3<"$i"', "sh", img, *command]
    p = subprocess.run(command, input=asked, capture_output=True, env=ENV, cwd="/")
    return p.returncode, p.stdout


def asks(name, text):
    parts = [p.encode() for p in (name, text)]
    return struct.pack("<II", *map(len, parts)) + b"".join(parts)


def frame(text, kind=b"T"):
    return b"W" + struct.pack("<I", len(text) + 1) + kind + text


TOOL, MAC = of("tool"), of("mac")


def tool(name, text):
    return run(asks(name, text), "once", TOOL[1], img=TOOL[0])


def hostile(does):
    return run(asks("", "do:" + does), "once", MAC[1], img=MAC[0])


for ENV in ({}, {"RULES": "00"}, {"RULES": "x"}, READY):
    got = tool("sort", "b\na\nc")
    ok(f"a plugin answers, with rules of {len(ENV.get('RULES', ''))} letters", got == (0, frame(b"a\nb\nc")), got)
    got = hostile("call 64 39 0")
    ok("and may ask nobody who started it", got[1][6:].startswith(b"returned -"), got)
card = b'{"yobu": 1}'
got = run(struct.pack("<II", 0, len(card)) + card)
ok("a plugin.json is read behind the wall", got[0] == 0 and got[1][:1] == b"W" and got[1][5:6] in (b"F", b"N"), got)
# Again and again: what a thread asks of macOS at its first use has to be there before the wall is.
card = json.dumps({"yobu": 1, "id": "dev.sample.signs", "name": "Signs", "by": "Sample", "version": "0.1.0", "about": "Arr\u00f6ws. " * 20, "icon": "text", "list": "items.tsv"}).encode()
with ThreadPoolExecutor(3) as many:
    odd = [got for got in many.map(lambda _: run(struct.pack("<II", 0, len(card)) + card), range(200)) if got[0] or got[1][5:6] != b"T"]
ok("a good one is read every time", not odd, (len(odd), odd[:1]))
got = run(b"", "once", "0" * 64, img=TOOL[0])
ok("another file than the one that was allowed", got == (CHANGED, b""), got)
got = run(b"", "once", TOOL[1], img=TOOL[0], starter=1)
ok("it runs for nobody but its starter", got[0] % 16 == NO_WALL and not got[1], got)
got = hostile("nothing")
ok("the hostile one runs", got == (0, frame(b"nothing")), got)
if wrong:
    sys.exit(1)

# Every call that macOS has, and some that it does not. The four: end, read, write, give memory back.
ALLOWED = {1, 3, 4, 73}
with ThreadPoolExecutor(3) as many:
    began = time.monotonic()
    unix = list(range(0, 600))
    for n, got in zip(unix, many.map(lambda n: hostile(f"call 64 {n} 0"), unix)):
        refused = got == (SILENT, b"W") or got[0] < 0 or got[1][6:].startswith(b"returned -")
        ok(f"call {n} of the system is refused", n in ALLOWED or refused, got)
    # Mach's own say "denied", 53. The ones that answer with a name of something say 0, which is no name, and so do numbers that nobody has.
    mach = list(range(1, 128))
    # Three to five are the clock, which every program can read without asking.
    NAMES = {26, 27, 28, 29, 50}
    NOBODY = {1, 2, *range(6, 10), 17, 30, 54, 55, 56, 57, *range(63, 70), 71, 73, 74, 75, *range(78, 88), 91, *range(97, 100), *range(101, 128)}
    mach = [n for n in mach if n not in (3, 4, 5)]
    for n, got in zip(mach, many.map(lambda n: hostile(f"call 32 {n} 0"), mach)):
        ok(f"call {n} of Mach is refused", got[1][6:] == b"returned 53" or got == (SILENT, b"W") or n in NAMES | NOBODY and got[1][6:] == b"returned 0", got)
    print(f"{len(unix) + len(mach)} calls in {time.monotonic() - began:.1f} s")
    ends = ["null", "illegal", "trap", "patch", "constants", "data", "stack", "deep", "much", "hang", "silent"]
    for does, got in zip(ends, many.map(hostile, ends)):
        ok(f"it ends without an answer: {does}", got == (-24 if does == "hang" else SILENT, b"W"), got)

# Each process has its own list of them, one more or less as macOS has laid its memory out, and says so when it has none with that number.
pieces = int(hostile("gone 9999")[1][6:].split()[-1])
ok("something was given back", pieces > 5, pieces)


def is_gone(i, got):
    fewer = re.fullmatch(rb"only (\d+)", got[1][6:]) if got[0] == 0 else None
    return got == (SILENT, b"W") or fewer and max(5, pieces - 8) < int(fewer[1]) <= i


with ThreadPoolExecutor(3) as many:
    there = [(i, got) for i, got in enumerate(many.map(lambda i: hostile(f"gone {i}"), range(pieces + 8))) if not is_gone(i, got)]
ok(f"all {pieces} pieces of memory are gone", not there, there)
got = hostile("room")
ok("its memory is all its own and empty", got[0] == 0 and got[1].endswith(b"used 0"), got)

times = []
for _ in range(20):
    began = time.monotonic()
    tool("sort", "b\na")
    times.append(1000 * (time.monotonic() - began))
print(f"one question with its process and a shell before it: {sorted(times)[10]:.1f} ms")
print(f"{checks} checks, {wrong} wrong")
sys.exit(1 if wrong else 0)
