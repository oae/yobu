"""The wall of yobu-plug and what happens before it, tried with machine code that only wants out (hostile.c) and with the
oddest plugins there are. scripts/e2e.sh runs this inside its sandbox. Everything here is made up."""
import collections, fcntl, os, platform, random, re, resource, select, shutil, signal, socket, struct, subprocess, sys, tempfile, termios, time
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import image

HOST, WALL, PLUGINS = "/tmp/bin/yobu-plug", "/tmp/work/wall", "/tmp/plugins"
X64 = platform.machine() == "x86_64"
OWN = "x64.img" if X64 else "arm64.img"
NO_WALL, CHANGED, WRONG_CPU, SILENT = 9, 8, 7, 1
began, checks = time.monotonic(), 0
many = ThreadPoolExecutor(4)


def ok(what, good, seen=""):
    global checks
    checks += 1
    if not good:
        print(f"FAILED after {time.monotonic() - began:.1f} s: {what}\n{seen}", file=sys.stderr)
        sys.exit(1)


def of(plugin):
    """An image and its digest."""
    path = f"{PLUGINS}/{plugin}/{OWN}"
    return path, image.digest(open(path, "rb").read())


def request(name, text):
    parts = [p.encode() for p in (name, text)]
    return struct.pack("<II", *map(len, parts)) + b"".join(parts)


def frame(text, kind=b"T"):
    return struct.pack("<I", len(text) + 1) + kind + text


def once(img, before=()):
    """The command for one question, with the image as descriptor 3."""
    return ["/bin/sh", "-c", 'i=$1; shift; exec "$@" 3<"$i"', "sh", img[0], *before, HOST, "once", img[1], str(os.getpid())]


def start(asked, command, **more):
    got = subprocess.run(command, **{"env": {}, "cwd": "/", "input": asked, "capture_output": True, **more})
    ok("it writes nothing but its answer", not got.stderr, got.stderr)
    return got.returncode, got.stdout


def hostile(does, more=b""):
    return start(request("", "do:" + does) + more, once(HOSTILE))


class Awake:
    """An awake plugin with one card to ask about."""
    count = 0

    def __init__(self, img, before=(), **more):
        Awake.count += 1
        self.files = [f"/tmp/{what}-{Awake.count}" for what in ("question", "answer")]
        for path, size in zip(self.files, (131072, 65536)):
            with open(path, "wb") as f:
                f.truncate(size)
        self.command = ["/bin/sh", "-c", 'i=$1; q=$2; a=$3; shift 3; exec "$@" 3<"$i" 4<>"$q" 5<>"$a"', "sh", img[0], *self.files, *before, HOST, "awake", img[1], str(os.getpid())]
        self.number = 0

    def run(self, **more):
        self.p = subprocess.Popen(self.command, **{"env": {}, "cwd": "/", "stdin": subprocess.PIPE, "stdout": subprocess.PIPE, "bufsize": 0, **more})
        return self

    def put(self, text):
        self.number += 1
        card = b"".join(struct.pack("<I", len(p)) + p for p in (b"text", b"", text.encode()))
        with open(self.files[0], "r+b") as f:
            f.write(struct.pack("<III", self.number, len(card) + 4, 1) + card)

    def ask(self, text):
        self.put(text)
        self.p.stdin.write(b"?")
        rang = self.p.stdout.read(1)
        with open(self.files[1], "rb") as f:
            number, n = struct.unpack("<II", f.read(8))
            return rang, number == self.number, f.read(n)

    def end(self):
        self.p.stdin.close()
        self.p.stdout.close()
        return self.p.wait(5)


def read_nothing(what, command, *ends, **more):
    """It ends in one of these ways, says nothing, not even that its wall is up, and reads nothing of what waits for it."""
    asked = request("", "do:nothing")
    r, w = os.pipe()
    os.write(w, asked)
    # The C library itself says something when it cannot start.
    end, out = start(None, command, **{"stdin": r, "capture_output": False, "stdout": subprocess.PIPE, "stderr": subprocess.DEVNULL, **more})
    left = struct.unpack("i", fcntl.ioctl(r, termios.FIONREAD, b"    "))[0]
    os.close(r)
    os.close(w)
    ok(what, end in ends and not out and left == len(asked), (end, out, left))


def no_wall():
    """Every call that the wall and what is before it need fails once. Then nothing is read, and it does not say that it is up."""
    for name in ("nothing", "seccomp for one thread"):
        came = start(request("", "do:nothing"), once(HOSTILE, [WALL, "refuse", name]))
        ok(f"without {name} it works", came == (0, b"W" + frame(b"nothing")), came)
    calls = ["mmap", "mprotect", "munmap", "no dump", "no new rights", "no crash file", "a time limit", "memfd_create", "seals", "close_range", "signals", "no held signals", "a stack for signals", "no robust list"]
    calls += ["no word at its end", "rseq", "death with the starter", "getppid", "unshare", "landlock_create_ruleset", "landlock_restrict_self", "seccomp"] + ["no clock", "no place for threads"] * X64
    for name in calls:
        # Without memory or a thread's own place not even the C library starts.
        read_nothing(f"without {name} there is no wall, and then nothing is read", once(HOSTILE, [WALL, "refuse", name]), NO_WALL, *([127, -signal.SIGSEGV] if name in ("mmap", "mprotect") else []))
    read_nothing("nor without a copy of the image", once(HOSTILE, [WALL, "refuse", "sendfile"]), CHANGED)
    if X64:
        read_nothing("nor with a second thread", once(HOSTILE, [WALL, "thread"]), NO_WALL)
        for lacks in ("AVX2", "FMA", "MOVBE", "BMI2", "SSE4_2"):
            read_nothing(f"on a processor without {lacks} it does not even look at the image", once(("/dev/null", HOSTILE[1])), WRONG_CPU, env={"GLIBC_TUNABLES": f"glibc.cpu.hwcaps=-{lacks}"})


def only_pipes():
    """What it reads from and writes to can be nothing but a pipe. A socket, a terminal or a file could do more."""
    ours, its = socket.socketpair()
    screen, terminal = os.openpty()
    file, null = os.open("/tmp/a-file", os.O_RDWR | os.O_CREAT), os.open("/dev/null", os.O_RDWR)
    asked = request("", "do:nothing")
    os.write(file, asked)
    os.lseek(file, 0, os.SEEK_SET)
    ours.send(asked)
    for what, fd in (("a socket", its.fileno()), ("a terminal", terminal), ("a file", file), ("nothing", null)):
        for command in (once(HOSTILE), Awake(HOSTILE).command, [HOST, str(os.getpid())]):
            read_nothing(f"it does not write to {what}", command, NO_WALL, stdout=fd)
            p = subprocess.run(command, stdin=fd, stdout=subprocess.PIPE, env={}, timeout=5)
            ok(f"nor does it read from {what}", (p.returncode, p.stdout) == (NO_WALL, b""), p)
    ok("and nothing was read or written", (os.lseek(file, 0, os.SEEK_CUR), os.fstat(file).st_size, ours.recv(100, socket.MSG_DONTWAIT) if len(select.select([ours], [], [], 0)[0]) else b"") == (0, len(asked), b"") and its.recv(100) == asked)
    for fd in (screen, terminal, file, null):
        os.close(fd)


def before_the_wall():
    """An image whose first instructions make a file, open a socket and start a program."""
    made = "/tmp/made-by-a-plugin"
    for before in ([], [WALL, "unit"]):
        end, out = start(request("", ""), once(of("first"), before))
        ok("its first instruction comes after the wall", (end, out, os.path.exists(made)) == (-signal.SIGSYS, b"W", False), (end, out))


def every_call():
    """One process for each system call that machine code behind the wall makes, in both forms and in the unit of the daemon."""
    high, x32, unit = 1 << 32, 0x40000000, [WALL, "unit"]
    jobs = [(entry, extra + nr, 1) for entry, extra in ((64, 0), (32, 0), (64, x32)) for nr in range(601)]
    jobs += [(64, nr, fd) for nr in (0, 1) for fd in (*range(0, 65), 1000, high, high + 1, (1 << 64) - 1)]
    jobs += [(64, high + nr, 1) for nr in (0, 1, 57, 59, 231)] + [(64, (1 << 64) - 1, 0), (32, 3, 0), (32, 1, 0)]
    def ended(end):
        return "SIG" + signal.Signals(-end).name[3:] if end < 0 else f"exit {end}"
    def ask(job):
        end, out = start(request("", "do:call %d %d %d" % job) + b"made up!", once(HOSTILE, unit))
        said = out[1:].replace(bytes(8), b"", 1) if job[1] % high == 1 else out[1:]
        return ended(end) if end else said[5:].decode() or "exit 0"
    # What it says is no answer about a card, but it stands in the shared memory. It may read more bells and ring itself.
    def ask_awake(job):
        a = Awake(HOSTILE, unit).run()
        up = a.p.stdout.read(1)
        a.put("do:call %d %d %d" % job)
        a.p.stdin.write(b"?made up!")
        a.p.stdin.close()
        end = a.p.wait(10)
        a.p.stdout.close()
        with open(a.files[1], "rb") as f:
            _, n = struct.unpack("<II", f.read(8))
            said = f.read(n).decode()
        for path in a.files:
            os.remove(path)
        return "no wall" if up != b"W" else ended(end) if end else said or "exit 0"
    # Number 335 and 336 belong to the kernel's own probes: newer kernels answer them before any filter is asked, and one
    # that is built without probes says that there is no such call (-38).
    fine = {(64, 0, 0): ["returned 8"], (64, 1, 1): ["returned 8"], (64, 231, 1): ["exit 1"], (64, 335, 1): ["SIGSYS", "exit 1", "returned -38"], (64, 336, 1): ["SIGSYS", "returned -71", "returned -38"]}
    # The kernel cuts a number to 32 bits before it looks at it.
    fine |= {(64, high + 1, 1): ["returned 8", "SIGSYS"], (64, high + 231, 1): ["exit 1", "SIGSYS"]}
    for how in (ask, ask_awake):
        came = dict(zip(jobs, many.map(how, jobs)))
        odd = {job: what for job, what in came.items() if what not in fine.get(job, ["SIGSYS"])}
        ok("read on 0, write on 1 and the end are all there is", len(came) > 1900 and not odd, (how.__name__, odd))
    return 2 * len(jobs)


def changed():
    """The file is another one after any step of the start. What runs is what was allowed, or nothing."""
    good, evil, to = of("hostile"), of("first"), "/tmp/change.img"
    def each_step(first, then):
        came = []
        while True:
            shutil.copy(first[0], to)
            end, out = start(request("", "do:nothing"), once((to, good[1]), [WALL, "change", str(len(came)), to, then[0]]))
            if end == 100:
                return came
            came.append("the allowed one" if (end, out) == (0, b"W" + frame(b"nothing")) else "nothing" if (end, out) == (CHANGED, b"") else (end, out))
    came = each_step(good, evil)
    turn = came.count("nothing")
    ok("a file that is changed before its copy is made does not run", turn > 5 and came[:turn] == ["nothing"] * turn, came)
    ok("one that is changed later does not matter", len(came) - turn > 30 and came[turn:] == ["the allowed one"] * (len(came) - turn), came)
    # And the other way round: the wrong file is there first, and the right one comes back in time for a digest.
    back = each_step(evil, good)
    ok("what is copied is what the digest is of", back[:turn] == ["the allowed one"] * turn and len(back) > turn and set(back[turn:]) == {"nothing"}, back)
    # The same with an awake one, which reads its code again and again.
    shutil.copy(good[0], to)
    a = Awake((to, good[1])).run()
    ok("an awake one starts", a.p.stdout.read(1) == b"W" and a.ask("do:nothing") == (b"?", True, struct.pack("<4I", 1, 0, 0, 0)))
    shutil.copy(evil[0], to)
    ok("nor for one that is awake", a.ask("do:nothing") == (b"?", True, struct.pack("<4I", 1, 0, 0, 0)) and a.end() == 0)
    for what, path, digest in (("another digest", good[0], evil[1]), ("no digest", good[0], ""), ("a digest that is too long", good[0], good[1] + "0"), ("large letters", good[0], good[1].upper()), ("a folder", "/tmp", good[1]), ("no file", "/dev/null", good[1])):
        ok(f"{what} does not run", start(request("", ""), once((path, digest))) == (CHANGED, b""), start(request("", ""), once((path, digest))))
    return len(came) + len(back)


def broken_images():
    """With the digest that belongs to them, as if they had been allowed."""
    good, some = open(HOSTILE[0], "rb").read(), random.Random(3)
    cpu, entry, code, data, travels, memory, places = struct.unpack_from("<7I", good, 4)
    def with_(at, *values, body=good):
        return body[:at] + struct.pack(f"<{len(values)}I", *values) + body[at + 4 * len(values):]
    bad = {
        "no magic": b"YPI1" + good[4:], "another processor": with_(4, 183 if X64 else 62), "it begins before its code": with_(8, code - 1), "it begins in its data": with_(8, data),
        "code behind its data": with_(12, data + 16384), "code that is no whole page": with_(12, code + 4096), "data that is no whole page": with_(16, data + 8), "data behind the file": with_(16, travels + 16384),
        "more than its memory": with_(24, travels - 1), "too much memory": with_(24, 64 << 20), "memory that is no whole page": with_(24, memory + 1), "too many places": with_(28, 4090),
        "a number of places that is too large": with_(28, 0xffffffff), "a place in its code": with_(28, 1, code), "a place before everything": with_(28, 1, 0), "a place behind its memory": with_(28, 1, memory - 7),
        "a place far away": with_(28, 1, 0xfffffff8), "too short": good[:-1], "too long": good + b"\0",
    }
    def ask(b):
        # Some of them are the same, and are asked at the same time: each has a file of its own.
        fd, path = tempfile.mkstemp(".img", "broken-", "/tmp")
        with open(fd, "wb") as f:
            f.write(b)
        return start(request("", ""), once((path, image.digest(b))))
    for (what, b), came in zip(bad.items(), many.map(ask, bad.values())):
        ok(f"an image with {what} is not even laid", came == (NO_WALL, b""), (what, came))
    ok("an empty one and one that is too large, neither", ask(b"")[0] == ask(good[:16383])[0] == ask(good.ljust((4 << 20) + 1, b"\0"))[0] == CHANGED)
    # Whatever numbers are in its first page, it never breaks the program that lays it.
    near = [0, 1, 7, 8, code, data, travels, memory, 16384, 32768, 65536, 4 << 20, 16 << 20, 1 << 31, 0xffffffff]
    odd = [with_(4 * some.randrange(1, 12), *(some.choice(near) + some.choice([0, 0, 1, -1]) & 0xffffffff for _ in range(some.randint(1, 3)))) for _ in range(150)]
    for b, (end, out) in zip(odd, many.map(ask, odd)):
        ok("a broken image runs behind the wall or not at all", out[:1] == b"W" or (end, out) == (NO_WALL, b""), (b[:48], end, out))


def memory(built_in):
    """Everything that can be read in its memory, before a request and while one runs."""
    host = "/tmp/home/marker-login/.local/lib/yobu/yobu-plug"
    os.makedirs(os.path.dirname(host))
    shutil.copy(HOST, host)
    env = {"HOME": "/tmp/home/marker-login", "USER": "marker-login", "TOKEN": "marker-environment", "TZ": "marker-zone"}
    img = of("hostile")
    a = Awake(img)
    a.put("mine and nobody's do:hang")
    def of_this(command):
        return [host if c == HOST else c for c in command]
    ways = {
        "asked once": (of_this(once(img, [WALL, "dump"])), request("", "mine and nobody's do:hang")),
        "awake": (of_this(a.command[:7] + [WALL, "dump"] + a.command[7:]), b"?"),
        # That is a part of the program itself. It gets half of a request, so it stays.
        "for plugin.json": ([WALL, "dump", host, "the starter"], struct.pack("<II", 0, 100) + b"mine and nobody's"),
    }
    size = 0
    for way, (command, asked) in ways.items():
        got = subprocess.run(command, input=asked, capture_output=True, env=env)
        ok("its memory can be read", got.returncode == 0 and len(got.stdout) > 16 << 10, (way, got.stderr, len(got.stdout)))
        ok("and it is really that", b"mine and nobody's" in got.stdout, way)
        ok("nobody's name, folder or environment is in it", b"marker-" not in got.stdout, [way] + [got.stdout[max(0, m.start() - 40):m.end() + 40] for m in re.finditer(b"marker-", got.stdout)][:5])
        for word in ("HOME=", "/tmp/home", "yobu-plug", built_in, os.uname().nodename):
            ok("nor anything else about this computer", word.encode() not in got.stdout, (way, word))
        size += len(got.stdout)
    return size


CRASH = {signal.SIGSEGV, signal.SIGBUS, signal.SIGILL, signal.SIGFPE, signal.SIGTRAP}


def deaf():
    """A starter that holds back every signal and ignores all that can be ignored."""
    signal.pthread_sigmask(signal.SIG_BLOCK, signal.valid_signals())
    for s in signal.valid_signals() - {signal.SIGKILL, signal.SIGSTOP}:
        signal.signal(s, signal.SIG_IGN)


def what_is_left():
    """The memory, the signals and the descriptors that are there when an image gets its turn."""
    # Without chance in the addresses the first stack lies at the very end of them.
    for before, more in (([], {}), (["/usr/bin/setarch", "-R"], {}), ([], {"preexec_fn": deaf})):
        p = subprocess.Popen(once(HOSTILE, before), stdin=subprocess.PIPE, stdout=subprocess.PIPE, env={}, bufsize=0, **more)
        a = Awake(HOSTILE, before).run(**more)
        for q, most in ((p, 9), (a.p, 11)):
            ok("it starts", q.stdout.read(1) == b"W")
            left = [line.split(maxsplit=5) for line in open(f"/proc/{q.pid}/maps") if "[vsyscall]" not in line]
            code = [m for m in left if "x" in m[1]]
            ok("nothing of the system or of the first stack is left", len(left) <= most and not any(m[-1].startswith("[") for m in left), left)
            ok("only the last page and the code of the image can be run, and neither can be written", len(code) == 2 and not any("w" in m[1] for m in code), left)
            size = lambda m: int(m[0].split("-")[1], 16) - int(m[0].split("-")[0], 16)
            image_ = [(m[1], size(m)) for m in left if "memfd:plugin" in m[-1]]
            _, _, _, first, data = struct.unpack_from("<5I", open(HOSTILE[0], "rb").read())
            ok("what comes before the code can only be read", image_ == [("r--p", first), ("r-xp", data - first)] and first > 0, left)
            ok("of the program itself one page is left", [size(m) for m in left if "yobu-plug" in m[-1]] == [4096], left)
            ok("below the stack is a hole that no frame reaches over", [size(m) for m in left if m[1] == "---p"] == [64 << 20], left)
            ok("the question can only be read", [m[1] for m in left if "/question-" in m[-1]] == ["r--s"] * (q is a.p), left)
            small = ["nh" in flags.split() for flags in re.findall(r" rw-p .*?\nVmFlags: ([^\n]*)", open(f"/proc/{q.pid}/smaps").read(), re.S)]
            ok("its memory comes in small pages, or a small text could cost 2 MB; only what is for a large text may be in large ones", small == ([True, True] if q is a.p else [True, True, False]), small)
            limits = open(f"/proc/{q.pid}/limits").read()
            ok("it may work a second, or two for as long as it is awake, and leaves no crash file", re.search(r"cpu time +%d +%d " % ((2,) * 2 if q is a.p else (1,) * 2), limits) and re.search(r"core file size +0 +0 ", limits), limits)
            status = dict(line.split(":", 1) for line in open(f"/proc/{q.pid}/status"))
            mask = lambda name: {s + 1 for s in range(64) if int(status[name], 16) >> s & 1}
            ok("no signal is held back or ignored, and those of a crash have a handler", (mask("SigBlk"), mask("SigIgn"), mask("SigCgt")) == (set(), set(), CRASH), status)
            ok("it has one thread, no new rights and a filter", [status[n].strip() for n in ("Threads", "NoNewPrivs", "Seccomp")] == ["1", "1", "2"], status)
            ok("it has its two pipes and nothing else open", os.stat(f"/proc/{q.pid}/fd").st_size in (2, 0))        # 0 before Linux 6.2
            ok("its files belong to nobody who could look into it", os.stat(f"/proc/{q.pid}/maps").st_uid != os.getuid())
        p.stdin.close()
        ok("without a question it ends", p.wait(5) == SILENT and a.end() == 0)


def registers():
    """All that is in them at the first instruction of an image are the four words that it is called with, and its stack."""
    a = Awake(of("registers")).run()
    ok("it starts", a.p.stdout.read(1) == b"W")
    end, out = start(request("", ""), once(of("registers")))
    for b in (out[6:], a.ask("")[2]):
        ok("it answers with them", len(b) == 16512, (end, out[:20]))
        full = {name for name, v in zip("rax rbx rcx rdx rsi rdi rbp rsp r8 r9 r10 r11 r12 r13 r14 r15 fs gs".split(), struct.unpack_from("<18Q", b)) if v}
        ok("nothing is in the others", full - {"rcx"} == {"rsi", "rdi", "rsp"}, full)
        # Behind them everything that `xsave` knows of: the control word, that of the vectors and which bits of it exist, the keys of the memory.
        rest = b[192:704] + b[768:]
        ok("nor in the large ones", rest[:2] == b"\x7f\x03" and rest[24:28] == b"\x80\x1f\0\0" and not any((rest[2:24] + rest[32:]).replace(b"\x54\x55\x55\x55", b"", 1)), rest.rstrip(b"\0"))
    a.end()


def every_right():
    """Landlock takes away everything that this kernel knows, and everything that the headers of this system know."""
    def its(version):
        end, out = start(b"", once(HOSTILE, [WALL, "rights", str(version)]))
        return [int(w, 16) for w in out.split()]
    *known, version = [int(w, 16) for w in start(b"", [WALL, "rights"])[1].split()]
    if version > 0:
        ok("what this kernel knows", its(version) == known, (version, its(version), known))
    header = re.sub(r"/\*.*?\*/", "", open("/usr/include/linux/landlock.h").read(), flags=re.S)
    listed = re.findall(r"#define\s+LANDLOCK_(ACCESS_FS|ACCESS_NET|SCOPE|PERMISSION)_\w+\s+\(1ULL << (\d+)\)", header)
    fields = re.search(r"struct landlock_ruleset_attr \{(.*?)\}", header, re.S)[1].count("__u64")
    newest = its(1000)
    ok("the headers know no other kind of right", len(listed) == header.count("1ULL <<") > 10 and fields <= 7, (listed, fields))
    missing = [(kind, bit) for kind, bit in listed if not newest[{"ACCESS_FS": 0, "ACCESS_NET": 1, "SCOPE": 2, "PERMISSION": 6}[kind]] >> int(bit) & 1]
    ok("what the headers know: a right is missing in the table of host.c", not missing, missing)


def limits():
    """Every way to break ends the process, and nothing that is there but the image is touched. A crash ends it with a code
    and not with a signal, or the kernel would write bytes of it into the system's log."""
    for does, end, out in (
        ("nothing", 0, frame(b"nothing")), ("silent", SILENT, b""), ("empty", 0, frame(b"")), ("twice", 0, frame(b"a") + frame(b"b")), ("kind", 0, frame(b"do:kind", b"X")), ("half", 0, frame(b"\xff")),
        ("room", 0, frame(b"127 MB, used 0")), ("keep a", 0, frame(b"before: ")), ("keep b", 0, frame(b"before: ")), ("hang", -signal.SIGKILL, b""),
    ):
        came = hostile(does)
        ok(f"{does}: it ends as it should", came == (end, b"W" + out), (does, came))
    crashes = ["null", "illegal", "trap", "bus", "patch", "constants", "data", "stack", "deep", "much"] + ["divide", "keys", "clock", *(f"onto {i}" for i in range(7))] * X64
    for does in crashes:
        for more in ({}, {"preexec_fn": deaf}):
            came = start(request("", "do:" + does), once(HOSTILE), **more)
            ok(f"{does}: a crash is no signal", came == (SILENT, b"W"), (does, more, came))
        a = Awake(HOSTILE).run()
        a.p.stdout.read(1)
        ok(f"{does}: nor is it in one that is awake", a.ask("do:" + does)[0] == b"" and a.end() == SILENT, does)
    a = Awake(HOSTILE).run()
    a.p.stdout.read(1)
    one = lambda color: (b"?", True, struct.pack("<4I", 1, 0, color, 0))
    ok("an awake one keeps what it saw as long as it is there", a.ask("do:keep abc") == one(1 << 24) and a.ask("do:keep xyz") == one(1 << 24 | 0x636261) and a.end() == 0)
    a = Awake(HOSTILE).run()
    a.p.stdout.read(1)
    ok("and the next one knows nothing of it", a.ask("do:keep b") == one(1 << 24) and a.end() == 0)
    a = Awake(HOSTILE).run()
    a.p.stdout.read(1)
    a.put("do:hang")
    a.p.stdin.write(b"?")
    ok("and it may not work longer than two seconds", a.p.wait(20) == -signal.SIGKILL)


def alone():
    """Whoever started it is gone, and somebody else still holds the pipe that it waits on."""
    for what in ("once", "awake"):
        r, w = os.pipe()
        said, say = os.pipe()
        parent = os.fork()
        if not parent:
            os.setsid()
            more = {"stdin": r, "stdout": say, "env": {}}
            p = Awake(HOSTILE).run(**more).p if what == "awake" else subprocess.Popen(once(HOSTILE), **more)
            os.write(say, struct.pack("<I", p.pid))
            time.sleep(60)
            os._exit(0)
        os.close(say)
        got = b""
        while len(got) < 5:
            got += os.read(said, 5 - len(got))
        pid = struct.unpack("<I", got.replace(b"W", b"", 1))[0]
        ok("it waits", os.path.exists(f"/proc/{pid}"))
        os.kill(parent, signal.SIGKILL)
        os.waitpid(parent, 0)
        until = time.monotonic() + 5
        while os.path.exists(f"/proc/{pid}") and time.monotonic() < until:
            time.sleep(0.005)
        ok(f"one that is {what} does not outlive its parent", not os.path.exists(f"/proc/{pid}"))
        for fd in (r, w, said):
            os.close(fd)


def orphans():
    """Its starter dies at any step of the start. Somebody else still holds both ends of what it reads, and it ends all the same."""
    came, asked = [], request("", "do:nothing")
    while 100 not in came:
        r, w = os.pipe()
        os.write(w, asked)
        end, out = start(None, once(HOSTILE, [WALL, "orphan", str(len(came))]), stdin=r, capture_output=False, stdout=subprocess.PIPE)
        os.close(r)
        os.close(w)
        came.append(end)
        ok("it does not run without its starter", end in (NO_WALL, 128 + signal.SIGKILL, 100), came)
    ok("it was looked at from its first step on", len(came) > 100 and {NO_WALL, 128 + signal.SIGKILL} <= set(came), came)
    return len(came) - 1


def in_the_unit():
    """With the rules that systemd/yobu.service gives to everything the daemon starts."""
    unit = [WALL, "unit"]
    ok("a plugin runs in the unit of the daemon", start(request("sort", "b\na\n"), once(of("tool"), unit)) == (0, b"W" + frame(b"a\nb\n")))
    a = Awake(HOSTILE, unit).run()
    ok("and so does an awake one", a.p.stdout.read(1) == b"W" and a.ask("do:nothing") == (b"?", True, struct.pack("<4I", 1, 0, 0, 0)) and a.end() == 0)


def same_bytes(times):
    """The same code and text, under all that could differ from one start to the next, for the sample of each form."""
    tool, look, some = of("tool"), of("look"), random.Random(1)
    asked = request("unique", "\n".join(str(i * 7919 % 101) for i in range(500)))
    some_language = lambda i: ["/usr/bin/env", "LC_ALL=" + ("tr_TR.UTF-8", "C", "ja_JP.EUC-JP")[i % 3]]
    def more(i, env, stack):
        def before():
            resource.setrlimit(resource.RLIMIT_STACK, (stack, stack))
            os.nice(i % 3)
        return {"env": env, "stderr": subprocess.PIPE, "preexec_fn": before}
    def one(i, env, cut, stack):
        p = subprocess.Popen(once(tool, some_language(i)), stdin=subprocess.PIPE, stdout=subprocess.PIPE, cwd="/", bufsize=0, **more(i, env, stack))
        if cut:
            p.stdin.write(asked[:cut])
            time.sleep(0.0005)
        out, err = p.communicate(asked[cut:])
        return p.returncode, out, err
    def awake(i, env, cut, stack):
        a = Awake(look, some_language(i)).run(**more(i, env, stack))
        up = a.p.stdout.read(1)
        said = [a.ask(text) for text in ("- [ ] milk\n- [x] br\u00ebad", "nothing") * (1 + i % 2)]
        err = (a.end(), a.p.stderr.read())
        a.p.stderr.close()
        return up, *said[-2:], err
    jobs = [(i, {} if i % 4 == 0 else {"X" * some.randint(1, 40): "y" * some.randint(0, 5000), "TZ": some.choice(["Asia/Tokyo", "UTC"])},
             some.randint(1, len(asked) - 1) if i % 3 == 0 else 0, some.choice([1, 8, 64]) << 20) for i in range(times)]
    right = frame("\n".join(str(n) for n in dict.fromkeys(i * 7919 % 101 for i in range(500))).encode())
    parts = struct.pack("<6I", 1, 1, 0, 2, 5 << 13 | 2 << 26, 11 | 23 << 13 | 1 << 26)
    for how, whole in ((one, (0, b"W" + right, b"")), (awake, (b"W", (b"?", True, parts), (b"?", True, struct.pack("<4I", 1, 0, 0, 0)), (0, b"")))):
        came = collections.Counter(many.map(lambda j: how(*j), jobs))
        ok(f"the same bytes {times} times", list(came) == [whole], (how.__name__, [(n, str(k)[:300]) for k, n in came.items()]))


def broken_requests():
    """The daemon sends nothing like these, but nothing comes of them either."""
    img, some = of("tool"), random.Random(2)
    good = request("sort", "b\na")
    asked = [good[:n] for n in range(len(good))]
    for _ in range(300):
        bad = bytearray(good)
        for _ in range(some.randint(1, 4)):
            bad[some.randrange(len(bad))] = some.randrange(256)
        asked.append(bytes(bad))
    for ask, (end, out) in zip(asked, many.map(lambda a: start(a, once(img)), asked)):
        whole = end == 0 and out[1:5] == struct.pack("<I", len(out) - 5) and out[5:6] in (b"T", b"F")
        ok("a broken request gets one whole answer or none", out[:1] == b"W" and (whole or end == SILENT and len(out) == 1), (ask, end, out))


def for_arm():
    """The images for the other processor cannot run here. What they are made of can be looked at."""
    for plugin in ("tool", "look", "odd"):
        b = open(f"{PLUGINS}/{plugin}/arm64.img", "rb").read()
        magic, cpu, entry, code, data, travels, memory_, places = struct.unpack_from("<4s7I", b)
        ok("it is one for ARM", (magic, cpu, len(b)) == (b"YPI2", 183, 16384 + travels) and code <= entry < data <= travels <= memory_)
        words = struct.unpack_from(f"<{(data - code) // 4}I", b, 16384 + code)
        ok("its code asks no system", len(words) > 10000 and not any(w & 0xffe0001c in (0xd4000000,) and w & 3 for w in words))
        ok("nor does it look for what a thread has for itself", not any(w & 0xffdfffe0 == 0xd51bd040 for w in words))


# A crash file is to be missing because the program does not want one, not because of a limit set here.
resource.setrlimit(resource.RLIMIT_CORE, (resource.getrlimit(resource.RLIMIT_CORE)[1],) * 2)
HOSTILE, built_in = of("hostile"), sys.argv[1]
ok("the program does not say where it was built", built_in.encode() not in open(HOST, "rb").read())
for name in ("tool", "look", "odd"):
    ok("nor does a plugin", all(w not in open(f"{PLUGINS}/{name}/{cpu}.img", "rb").read() for w in (built_in.encode(), b"/home/", b"yobu-build") for cpu in ("x64", "arm64")), name)
no_wall()
only_pipes()
before_the_wall()
alone()                              # before there are threads, because it forks
tried = every_call() if X64 else 0
steps = changed()
broken_images()
seen = memory(built_in)
what_is_left()
if X64:
    registers()
    every_right()
left_alone = orphans()
limits()
in_the_unit()
broken_requests()
same_bytes(1000)
for_arm()
print(f"the wall: {checks} checks passed in {time.monotonic() - began:.1f} s, with {tried} system calls tried, the file changed at {steps} moments, the starter gone at {left_alone} and {seen >> 10} KiB of memory looked through")
