"""The wall of yobu-plug, tried from both sides: with machine code in the place of the engine, and with the oddest
plugins there are. scripts/e2e.sh runs this inside its sandbox. Everything here is made up."""
import collections, fcntl, os, platform, random, re, resource, shutil, signal, struct, subprocess, sys, termios, time
from concurrent.futures import ThreadPoolExecutor

HOST, WALL, HERE = "/tmp/bin/yobu-plug", "/tmp/work/wall", os.path.dirname(os.path.abspath(__file__))
began, checks = time.monotonic(), 0
many = ThreadPoolExecutor(4)


def ok(what, good, seen=""):
    global checks
    checks += 1
    if not good:
        print(f"FAILED after {time.monotonic() - began:.1f} s: {what}\n{seen}", file=sys.stderr)
        sys.exit(1)


def request(code, action, text, kind=b"R"):
    parts = [p if isinstance(p, bytes) else p.encode() for p in (code, action, text)]
    return kind + struct.pack("<III", *map(len, parts)) + b"".join(parts)


def frame(kind, body=b""):
    return b"W" + struct.pack("<I", len(body) + 1) + kind + body


def start(asked, *command, **more):
    got = subprocess.run(command or [HOST], **{"env": {}, "cwd": "/", "input": asked, "capture_output": True, **more})
    ok("it writes nothing but its answer", command or not got.stderr, got.stderr)
    return got.returncode, got.stdout


def answer(code, action, text):
    end, out = start(request(code, action, text))
    ok("an answer is one frame", end == 0 and out[:1] == b"W" and out == frame(out[5:6], out[6:]), (end, out[:200]))
    return out[5:6], out[6:]


def source(name):
    return open(f"{HERE}/{name}").read()


def no_wall():
    """Every call that builds the wall is refused once. Then nothing is read, and it does not say that it is up."""
    asked = request("export const run = (t) => t;", "run", "a")
    for name in ("nothing", "mmap", "mprotect", "munmap", "rt_sigaction", "sigaltstack", "prctl", "prlimit64", "seccomp", "close_range", "landlock_restrict_self"):
        r, w = os.pipe()
        os.write(w, asked)
        end, out = start(None, WALL, "refuse", name, HOST, stdin=r)
        left = struct.unpack("i", fcntl.ioctl(r, termios.FIONREAD, b"    "))[0]
        os.close(r)
        os.close(w)
        if name == "nothing":
            ok("the same without a refusal works", (end, out, left) == (0, frame(b"T", b"a"), 0), (end, out, left))
        else:
            ok(f"without {name} there is no wall, and then nothing is read", end != 0 and out == b"" and left == len(asked), (end, out, left))


def every_call():
    """One process for each system call that machine code behind the wall tries."""
    high, x32 = 1 << 32, 0x40000000
    jobs = [(entry, extra + nr, 1) for entry, extra in ((64, 0), (32, 0), (64, x32)) for nr in range(601)]
    jobs += [(64, nr, fd) for nr in (0, 1) for fd in (*range(0, 65), 1000, high, high + 1, (1 << 64) - 1)]
    jobs += [(64, high + nr, 1) for nr in (0, 1, 57, 59, 231)] + [(64, (1 << 64) - 1, 0), (32, 3, 0), (32, 1, 0)]
    pieces = [jobs[i::8] for i in range(8)]
    def ask(piece):
        got = subprocess.run([WALL, "calls", HOST], input="".join("%d %d %d\n" % j for j in piece), capture_output=True, text=True)
        ok("the wall can be tried", got.returncode == 0 and got.stdout.count("\n") == len(piece), (got.returncode, got.stderr))
        return got.stdout.splitlines()
    came = {job: what for piece, whats in zip(pieces, many.map(ask, pieces)) for job, what in zip(piece, whats)}
    # Number 335 and 336 belong to the kernel's own probes: newer kernels answer them before any filter is asked.
    fine = {(64, 0, 0): ["returned 8"], (64, 1, 1): ["returned 8"], (64, 231, 1): ["exit 1"], (64, 335, 1): ["SIGSYS", "SIGILL"], (64, 336, 1): ["SIGSYS", "returned -71"]}
    # The kernel cuts a number to 32 bits before it looks at it.
    fine |= {(64, high + 1, 1): ["returned 8", "SIGSYS"], (64, high + 231, 1): ["exit 1", "SIGSYS"]}
    odd = {job: what for job, what in came.items() if what not in fine.get(job, ["SIGSYS"])}
    ok("read on 0, write on 1 and the end are all there is", len(came) > 1900 and not odd, odd)
    return len(came)


def memory(built_in):
    """Everything that can be read in its memory, before a request and while one runs."""
    home = "/tmp/home/marker-login"
    host = home + "/.local/lib/yobu/yobu-plug"
    os.makedirs(os.path.dirname(host))
    shutil.copy(HOST, host)
    env = {"HOME": home, "USER": "marker-login", "TOKEN": "marker-environment", "LD_PRELOAD": "", "TZ": "marker-zone"}
    asked = request("export function run(t) { const it = 'its-' + t + '-found'; for (;;) it.length; }", "run", "own")
    got = subprocess.run([WALL, "dump", host, "marker-argument"], input=asked, capture_output=True, env=env)
    ok("its memory can be read", got.returncode == 0 and len(got.stdout) > 4 << 20, (got.stderr, len(got.stdout)))
    ok("and it is really that", b"its-own-found" in got.stdout)
    ok("nobody's name, folder, environment or argument is in it", b"marker-" not in got.stdout, [got.stdout[max(0, m.start() - 40):m.end() + 40] for m in re.finditer(b"marker-", got.stdout)][:5])
    for word in ("HOME=", "/tmp/home", "yobu-plug", built_in, os.uname().nodename):
        ok("nor anything else about this computer", word.encode() not in got.stdout, word)
    return len(got.stdout)


def reach():
    """All that a plugin finds, against the stored list."""
    kind, now = answer(source("walk.js"), "run", "")
    kept = source("reach.txt").splitlines()
    now = now.decode().splitlines()
    ok("a plugin reaches what it did before, and nothing else", kind == b"T" and now == kept, "\n".join(["new: " + x for x in now if x not in kept] + ["gone: " + x for x in kept if x not in now]))
    ways = """const F = (() => {}).constructor, all = {
      eval: () => (0, globalThis.eval)("1"), direct: () => eval("1"), make: () => F("return 1")(), build: () => new F("return 1")(), reflect: () => Reflect.construct(F, ["return 1"]),
      bind: () => F.bind(null, "return 1")(), empty: () => F(), generator: () => (function* () {}).constructor("yield 1"), async: () => (async () => {}).constructor("return 1"),
      heir: () => new (class extends F {})("return 1")(), timer: () => setTimeout("1"), wasm: () => WebAssembly.compile, chance: () => Math.random(), worker: () => new Worker("a"),
      fetch: () => fetch("https://page.test"), load: () => require("fs"), system: () => process.env, scripts: () => std.evalScript("1"), files: () => os.open("/etc/passwd") };
    export function run() { return Object.entries(all).map(([name, f]) => { try { return name + " " + f(); } catch (e) { return ""; } }).join(""); }
    export function load() { return import("main.js"); }"""
    ok("no text becomes code, and there is no chance, no file and no network", answer(ways, "run", "") == (b"T", b""), answer(ways, "run", ""))
    ok("nor does it load anything", answer(ways, "load", "")[0] in (b"N", b"F") and answer('import "/etc/passwd"; export const run = (t) => t;', "run", "a") == (b"F", b""))


def same_bytes(times):
    """The same code and text, under all that could differ from one start to the next."""
    code, some = source("odd.js"), random.Random(1)
    def once(i, env, cut, stack):
        def before():
            resource.setrlimit(resource.RLIMIT_STACK, (stack, stack))
            os.nice(i % 3)
        asked = request(code, "near" if i % 5 == 4 else "run", "ü" * 9)
        p = subprocess.Popen([HOST] + ["a" * (i % 300)] * (i % 2), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env, cwd="/", preexec_fn=before, bufsize=0)
        if cut:
            p.stdin.write(asked[:cut])
            time.sleep(0.0005)
        out, err = p.communicate(asked[cut:])
        return i % 5 == 4, p.returncode, out, err
    jobs = [(i, {} if i % 4 == 0 else {"X" * some.randint(1, 40): "y" * some.randint(0, 5000), "TZ": some.choice(["Asia/Tokyo", "UTC"]), "LC_ALL": some.choice(["tr_TR.UTF-8", "C"])},
             some.randint(1, len(code)) if i % 3 == 0 else 0, some.choice([1, 8, 64]) << 20) for i in range(times)]
    came = collections.Counter(many.map(lambda j: once(*j), jobs))
    ok(f"the same bytes {times} times", len(came) == 2 and all(end == 0 and out[5:6] == b"T" and not err for _, end, out, err in came), [(n, k[0], k[1], len(k[2]), k[2][:20]) for k, n in came.items()])


def limits():
    """A limit ends it, and no plugin gets to see one."""
    loops = {
        "a loop": "for (;;) try { for (;;) t += 1, t = ''; } catch { return 'caught'; } finally { continue; }",
        "a sort": "for (;;) try { [3, 2, 1].sort(() => { for (;;); }); } catch { return 'caught'; }",
        "a search": "try { return String(/^(a+)+$/.test('a'.repeat(60) + 'b')); } catch { return 'caught'; }",
        "a number": "try { for (;;) (3n ** 600000n).toString(); } catch { return 'caught'; }",
    }
    asked = [request(f"export function run(t) {{ {body} }}", "run", "a") for body in loops.values()] + [request("for (;;);", "run", "a")]
    from_ = time.monotonic()
    for name, (end, out) in zip([*loops, "one while loading"], many.map(start, asked)):
        ok(f"{name} without an end is stopped", end == -signal.SIGKILL and out == b"W", (end, out))
    ok("after a second of work", 0.9 < time.monotonic() - from_ < 8, time.monotonic() - from_)
    full = {
        "calls": "try { return run(t) + 1; } catch { return 'caught'; }",
        "blocks": "const k = []; try { for (;;) k.push(new Uint8Array(4000)); } catch { return 'caught'; }",
        "one block": "try { return String(new Uint8Array(1 << 30).length); } catch { return 'caught'; }",
        "a long text": "try { for (;;) t += t; } catch { return 'caught'; }",
        "brackets": "try { JSON.parse('['.repeat(3000000)); } catch (e) { return e instanceof SyntaxError ? 'x' : 'caught'; }",
        "a deep pattern": "try { return String(new RegExp('('.repeat(3000000))); } catch (e) { return e instanceof SyntaxError ? 'x' : 'caught'; }",
    }
    for name, body in full.items():
        kind, text = answer(f"export function run(t) {{ {body} }}", "run", "a")
        ok(f"its memory is full of {name}", b"caught" not in text and (kind == b"F" or text == b"x"), (kind, text[:50]))
    holds = "export function run(t) { const all = []; for (let i = 0; i < 40; i++) all.push(new Uint8Array(1 << 20)); return 'held'; }"
    ok("there are 32 MB for a small text and more for a large one", answer(holds, "run", "a") == (b"F", b"") and answer(holds, "run", "a" * 100000) == (b"T", b"held"))


def broken_requests():
    """The daemon sends nothing like these, but nothing comes of them either."""
    good, some = request("export const run = (t) => t;", "run", "text"), random.Random(2)
    asked = [good[:n] for n in range(len(good))]
    for _ in range(400):
        bad = bytearray(good)
        for _ in range(some.randint(1, 4)):
            bad[some.randrange(len(bad))] = some.randrange(256)
        asked.append(bytes(bad))
    for ask, (end, out) in zip(asked, many.map(start, asked)):
        whole = end == 0 and out[1:5] == struct.pack("<I", len(out) - 5) and out[5:6] in (b"T", b"N", b"F")
        ok("a broken request gets one whole answer or none", out[:1] == b"W" and (whole or end == 1 and len(out) == 1), (ask, end, out))


# A crash file is to be missing because the program does not want one, not because of a limit set here.
resource.setrlimit(resource.RLIMIT_CORE, (resource.getrlimit(resource.RLIMIT_CORE)[1],) * 2)
built_in = sys.argv[1]
ok("the program does not say where it was built", built_in.encode() not in open(HOST, "rb").read())
ok("its own malloc holds", subprocess.run(["/tmp/work/memory"]).returncode == 0)
no_wall()
tried = every_call() if platform.machine() == "x86_64" else 0
seen = memory(built_in)
reach()
limits()
broken_requests()
same_bytes(1000)
print(f"the wall: {checks} checks passed in {time.monotonic() - began:.1f} s, with {tried} system calls tried and {seen >> 10} KiB of memory looked through")
