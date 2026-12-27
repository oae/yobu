"""The outside of scripts/figures.sh: prepares what is measured, starts the sandboxes, and compares. See there."""
import argparse, collections, fcntl, glob, hashlib, importlib.util, json, os, re, secrets, shutil, signal, statistics, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
import pictures

root = os.path.dirname(os.path.dirname(here))
work = os.path.join(root, "build/figures")
TOOLS = ["bwrap", "taskset", "Hyprland", "hyprctl", "dbus-daemon", "gnome-keyring-daemon", "secret-tool", "wl-copy", "foot", "pango-view"]


class Figure:
    """What is measured. `found`: its name in what the sandboxes write. `readme`: the first cell of its row in README.md, or a pattern in the text there.
    `noise`: how much more than the README says, and than the old programs need, it may be before it counts as worse. `most`: more than that is too much, whatever it is compared with.
    `slow`: left out by --quick."""

    def __init__(self, name, found, unit, noise, readme=None, take=statistics.median, pick=None, slow=False, most=None):
        self.name, self.found, self.unit, self.noise, self.readme, self.take, self.slow = name, found, unit, noise, readme, take, slow
        self.pick, self.most, self.said, self.words = pick or (lambda v: v), most, None, ""


# Seconds it may wait for a machine that is too busy, rounds with each program in turn, openings and starts of the shelf in a round, and what is done in it.
QUICK = ["300", "1", "6", "4", "look", "big", "paste", "hundred"]
FULL = ["900", "3", "8", "8", "look", "big", "paste", "paste-unit", "hundred"]
STAGES = {"newest": "big", "letter": "big", "copy": "big", "paste": "paste", "paste unit": "paste-unit", "processor": "hundred"}  # the others are found in "look"
LOOSE = 2  # times as much noise in the one round of --quick
HOLDS, NOT_COMPARED, TOO_BUSY, BROKEN = "holds", "not compared", "TOO BUSY", "BROKEN"
PSS, PRIVATE = (lambda v: v[0]), (lambda v: v[1])
wrong = lambda v: 100 * sum(x[0] for x in v) / sum(x[1] for x in v)
# Where the noise comes from: the same programs as old and new, 2026-12-27, on the machine the README was written on. In 99 of 100 draws of a full run out of
# eight rounds the medians were not further apart than: first movement 0.2 ms, opening 0.5, not running yet 5, closing 0.4, search 1.7, new pictures 4,
# newest 0.1, letter 0.2, copy 0.3, 5 MB 2.0 and as installed 2.8, processor time 50 ms, late frames 0.5, 0.4, 0.8 and 2. The second number is above that.
# Memory is the same to 0.1 MB from run to run, but as in the README's runs the kernel may or may not give the daemon a page of 2 MB; as installed it never does.
# There PSS still moves by up to 0.6 MB with what else on this machine has the same libraries in memory. What is private does not.
# The first number leaves room for the README's rounding and for another day: its programs gave 5.7 to 5.9, 139.1 to 139.6, 21 to 29, 102.4 to 102.8, 79 to 81,
# 0.85 to 0.92, 7.6 to 8.0, 2.9 to 3.3, 15.6 to 18.5 ms, 3.4 to 3.8 s and 14.1 to 16.4 s.
FIGURES = [
    Figure("Opening, first movement", "opening first", "ms", (2, 1), "Opening, first movement"),
    Figure("Opening, finished", "opening last", "ms", (3, 2), "Opening, finished"),
    Figure("Opening, first movement, shelf not running yet", "cold first", "ms", (5, 5), r"first movement takes\s+about ([\d.,]+) (ms)"),
    Figure("Closing, finished", "closing last", "ms", (3, 2), "Closing, finished"),
    Figure("Search, results in place", "search last", "ms", (3, 3), "Search, results in place"),
    Figure("Memory while waiting", "readme waiting", "MB", (.5, 2.3), "Memory while waiting", pick=PSS),
    Figure("Memory with the shelf open", "readme open", "MB", (.5, 2.3), "Memory with the shelf open", pick=PSS),
    # Of the old programs the README's limit alone counts: those from before Emoji was a place of its own open at the clipboard.
    Figure("Memory with the shelf open at Emoji", "emoji open", "MB", (.5, float("inf")), "Memory with the shelf open", pick=PSS),
    Figure("Memory after use, closed for a minute", "readme closed", "MB", (.5, 2.3), "Memory after use, closed for a minute", pick=PSS, slow=True),
    Figure("Newest 100 of 4,258 clips (206 MB)", "newest", "ms", (.3, .15), "Newest 100 of 4,258 clips (206 MB)"),
    Figure("One letter searched in them", "letter", "ms", (.8, .4), "One letter searched in them"),
    Figure("A new copy added to them and listed", "copy", "ms", (.6, .4), "A new copy added to them and listed"),
    Figure("Reading the text in a 4K screenshot", "reading", "s", (.3, .2), "Reading the text in a 4K screenshot, 3,200 characters", pick=PSS, slow=True),
    Figure("Reading a 4K screen full of small letters", "reading full", "s", (2, 1.5), r"about\s+([\d.,]+) (s)\s+for\s+a\s+4K\s+screen\s+full", pick=PSS, slow=True),
    Figure("Wrong characters in 36 pictures", "wrong", "%", (.05, .02), "Wrong characters in that text (36 pictures)", slow=True, take=wrong),
    Figure("5 MB picture back to the clipboard", "paste", "ms", (2.5, 2.5), "5 MB picture back to the clipboard"),
    # Not in the README: only compared with the old programs.
    Figure("Wrong characters in the 4K pictures", "wrong in 4K", "%", (0, .1), slow=True, take=wrong, most=2),
    Figure("Frames late in an opening", "opening late", "", (0, 1), take=statistics.fmean),
    Figure("Frames late in a closing", "closing late", "", (0, 1), take=statistics.fmean),
    Figure("Frames late in a search", "search late", "", (0, 1.5), take=statistics.fmean),
    Figure("Frames late in a second of scrolling", "scrolling late", "", (0, 3), take=statistics.fmean),
    Figure("Search, new pictures faded in", "pictures last", "ms", (0, 5)),
    # The README says it for the daemon started by hand; it has to be true for the one that is installed.
    Figure("5 MB picture back, as installed", "paste unit", "ms", (0, 3.5), slow=True, most=16),
    Figure("Memory while waiting, private", "readme waiting", "MB", (0, 2.2), pick=PRIVATE),
    Figure("Memory with the shelf open, private", "readme open", "MB", (0, 2.2), pick=PRIVATE),
    Figure("Memory closed for a minute, private", "readme closed", "MB", (0, 2.2), pick=PRIVATE, slow=True),
    Figure("Memory while waiting, as installed", "unit waiting", "MB", (0, .5), pick=PSS),
    Figure("Memory while waiting, as installed, private", "unit waiting", "MB", (0, .2), pick=PRIVATE),
    Figure("Memory with the shelf open, as installed", "unit open", "MB", (0, 1), pick=PSS),
    Figure("Memory with the shelf open, as installed, private", "unit open", "MB", (0, .3), pick=PRIVATE),
    Figure("Memory closed for a minute, as installed", "unit closed", "MB", (0, .5), pick=PSS, slow=True),
    Figure("Memory closed for a minute, as installed, private", "unit closed", "MB", (0, .2), pick=PRIVATE, slow=True),
    Figure("Wake-ups a minute while the closed shelf waits", "unit closed wakes", "", (0, 5), slow=True, most=15),
    Figure("Wake-ups a minute when it has left", "unit idle wakes", "", (0, 5), slow=True, most=15),
    Figure("Processor time for 100 copies", "processor", "ms", (0, 60)),
]


def readme():
    """The values as README.md has them now: the last column of the table, and the one in the text below it."""
    text = open(os.path.join(root, "README.md")).read()
    rows = {c[0]: c[-1] for c in ([x.strip() for x in l.strip("|\n ").split("|")] for l in text.splitlines() if l.startswith("|"))}
    for f in FIGURES:
        if f.readme is None:
            continue
        found = re.search(r"([\d.,]+) (\S+)$", rows[f.readme]) if f.readme in rows else re.search(f.readme, text)
        if not found or found[2] != f.unit:
            sys.exit(f"README.md has no value in {f.unit} for: {f.name}")
        f.said, f.words = float(found[1].replace(",", "")), (rows[f.readme] if f.readme in rows else f"about {found[1]} {found[2]}")


UNITS = {"yobu.service": ["Environment=MALLOC_TRIM_THRESHOLD_=131072 BLOOD_THREADS=2", "MemoryTHP=disable"]}


def units():
    """What world.py does as Yobu's systemd units do it. When they change, "as installed" would no longer be true."""
    for unit, known in UNITS.items():
        if re.findall(r"^(?:Environment|MemoryTHP)=.*", open(os.path.join(root, "systemd", unit)).read(), re.M) != known:
            sys.exit(f"systemd/{unit} starts Yobu in another way now: change UNITS in figures.py and the class Yobu in world.py")


# The sandboxes.
def cores():
    """Two groups of cores that share no cache, so that what is timed always runs in the same place. One group where there is only one."""
    groups = []
    for f in sorted(glob.glob("/sys/devices/system/cpu/cpu[0-9]*/cache/index3/shared_cpu_list"), key=lambda f: int(re.search(r"cpu(\d+)", f)[1])):
        group = set()
        for part in open(f).read().strip().split(","):
            a, _, b = part.partition("-")
            group |= set(range(int(a), int(b or a) + 1))
        if group not in groups:
            groups.append(group)
    return (groups + groups)[:2] if groups else [os.sched_getaffinity(0)] * 2


class Run:
    def __init__(self, names, kept, gpu, out=None):
        self.names, self.kept, self.gpu, self.found, self.failed, self.twice = names, kept, gpu, collections.defaultdict(list), [], []
        self.out = out or work + "/out"
        shutil.rmtree(self.out, True)

    def box(self, what, args, on, names=None, writes=False, seconds=600, again=False):
        """One sandbox: a home, a runtime folder, a bus, a network and a compositor of its own. Nothing of the session is in it. When its compositor,
        bus or keyring does not start, it gets a second try; what fails after that has to do with Yobu."""
        out = f"{self.out}/{what}" + "-again" * again
        calm = f"{work}/kept/calm-{min(on)}-{os.uname().release}"  # how quick these cores are when nobody else needs them, as far as earlier runs know
        os.makedirs(out)
        devices = [x for d in ["/dev/dri", *glob.glob("/dev/nvidia[0-9]*"), "/dev/nvidiactl", "/dev/nvidia-modeset", "/dev/nvidia-uvm"] if os.path.exists(d) for x in ("--dev-bind", d, d)]
        kept = [x for n, where in self.kept.items() for x in ("--bind" if writes else "--ro-bind", where, "/tmp/kept/" + n)]
        env = dict(PATH="/usr/bin", LANG="C.UTF-8", HOME="/tmp/home", XDG_RUNTIME_DIR="/tmp/run", DBUS_SESSION_BUS_ADDRESS="unix:path=/tmp/run/bus",
                   DBUS_SYSTEM_BUS_ADDRESS="unix:path=/nonexistent", GPU=self.gpu or "", PROGRAMS=" ".join(names or self.names), CALM=open(calm).read() if os.path.exists(calm) else "")
        box = subprocess.Popen(
            ["taskset", "-c", ",".join(map(str, sorted(on))), "bwrap", "--die-with-parent", "--new-session", "--unshare-user", "--uid", "1000", "--gid", "1000", "--unshare-pid", "--unshare-ipc", "--unshare-net",
             "--cap-add", "CAP_SYS_PTRACE", "--ro-bind", "/", "/", "--dev", "/dev", *devices, "--proc", "/proc", *(x for d in ["home", "root", "run", "tmp", "var/tmp"] for x in ("--tmpfs", "/" + d)),
             "--ro-bind", here, "/tmp/figures", "--ro-bind", work + "/host", "/tmp/host", "--bind", out, "/tmp/out", *(x for n in self.names for x in ("--ro-bind", f"{work}/programs/{n}", "/tmp/programs/" + n)), *kept,
             "--ro-bind", work + "/kept/key", "/tmp/kept/key", "--dir", "/tmp/run", "--chmod", "0700", "/tmp/run", "--dir", "/tmp/home", "--clearenv", *(x for k, v in env.items() for x in ("--setenv", k, v)),
             "--chdir", "/tmp", "python3", "-I", *args], stdout=subprocess.DEVNULL, stderr=open(out + "/errors", "w"))
        try:
            code = box.wait(seconds)
        except subprocess.TimeoutExpired:
            box.kill()
            box.wait()
            code = f"not done after {seconds} s"
        found = [json.loads(l) for f in glob.glob(out + "/*.jsonl") for l in open(f)]
        if code and not again and "world.py" in args[0] and ["", "ready", True] not in found:
            return self.box(what, args, on, names, writes, seconds, True)
        for program, figure, value in found:
            self.found[program, figure].append(value)
            if figure == "fault":
                self.failed.append(value)
            if figure == "quickest":
                open(calm, "w").write(" ".join(map(str, value)))
        if code:
            last = [l for l in open(out + "/errors").read().strip().splitlines() if l][-1:]
            self.failed.append(f"{what}: {(last or [code])[0]}")
        return not code


# What is prepared.
def host():
    """Builds the compositor that holds the nested Hyprland, every time: wlroots may be another one by now."""
    run = lambda *a: subprocess.run(a, capture_output=True, text=True, check=True).stdout.strip()
    version = max((n for n in run("pkg-config", "--list-package-names").split() if n.startswith("wlroots-")), key=lambda n: [int(x) for x in re.findall(r"\d+", n)])
    run("wayland-scanner", "server-header", run("pkg-config", "--variable=pkgdatadir", "wayland-protocols") + "/stable/xdg-shell/xdg-shell.xml", work + "/xdg-shell-protocol.h")
    run("cc", "-O2", "-DWLR_USE_UNSTABLE", "-I" + work, "-o", work + "/host", here + "/host.c", *run("pkg-config", "--cflags", "--libs", version, "wayland-server", "libdrm").split())


def programs(folder, name):
    """A copy of the built programs, with their plugins, so that a build during the measurement changes nothing."""
    where = f"{work}/programs/{name}"
    folder = os.path.realpath(folder)
    for x in ["yobu", "yobu-shelf", "yobu-lens"]:
        if not os.access(f"{folder}/{x}", os.X_OK):
            sys.exit(f"{folder} has no {x}: run scripts/build.sh")
    os.makedirs(where)
    for x in sorted(os.listdir(folder)):
        of = os.path.join(folder, x)
        if x.startswith("yobu") and os.path.isfile(of) and os.access(of, os.X_OK):
            shutil.copy2(of, where)
        elif x == "plugins":
            shutil.copytree(of, where + "/plugins")
    return where


def fingerprint(*files):
    h = hashlib.sha256()
    for f in files:
        h.update(open(f, "rb").read())
    return h.hexdigest()[:16]


def drawn():
    """The pictures of known text."""
    where = f"{work}/kept/pictures-{fingerprint(here + '/pictures.py')}"
    if not os.path.exists(where):
        shutil.rmtree(where + ".part", True)
        pictures.make(where + ".part")
        os.rename(where + ".part", where)
    return where


def lacking(gpu):
    """What a nested compositor needs and this machine does not have."""
    modules = [m for m in ["PIL", "numpy", "gi"] if importlib.util.find_spec(m) is None]
    return [t for t in TOOLS if not shutil.which(t)] + [f"python's {m}" for m in modules] + ([] if gpu else ["a GPU (/dev/dri/renderD*)"])


def measure(names, quick, say):
    """Runs everything and returns what was found and what failed."""
    kept, gpu = {}, os.environ.get("YOBU_GPU") or next(iter(sorted(glob.glob("/dev/dri/renderD*"))), None)
    run, (fast, other) = Run(names, kept, gpu), cores()
    want = lacking(gpu)
    if want:
        run.failed.append("no nested compositor without " + ", ".join(want))
    else:
        try:
            host()
        except (subprocess.CalledProcessError, OSError, ValueError) as e:
            want = ["host.c"]
            run.failed.append("no nested compositor, its host cannot be built: " + ((getattr(e, "stderr", "") or str(e)).strip().splitlines() or ["?"])[0])
    if want:
        open(work + "/host", "a").close()
    if not os.path.exists(work + "/kept/key"):
        with open(os.open(work + "/kept/key", os.O_WRONLY | os.O_CREAT, 0o600), "w") as f:
            f.write(secrets.token_hex(16))
    for n in names:
        where = f"{work}/programs/{n}"
        kept[n] = f"{work}/kept/{fingerprint(where + '/yobu', where + '/yobu-lens', here + '/clips.py')}"
        os.makedirs(kept[n], exist_ok=True)
    if not quick:
        fonts = pictures.missing()
        if fonts or "python's PIL" in want or "python's numpy" in want or "bwrap" in want:
            run.failed.append("no pictures of known text without " + ", ".join(fonts or ["bwrap and python's PIL and numpy"]))
        else:
            kept["pictures"] = drawn()
    for old in os.listdir(work + "/kept"):
        if old != "key" and not old.startswith("calm") and f"{work}/kept/{old}" not in kept.values() and not (quick and old.startswith("pictures")):
            shutil.rmtree(f"{work}/kept/{old}")

    with ThreadPoolExecutor(16) as pool:
        # What is no matter of time: all at once.
        fills = {} if want else {(kept[n], history): n for n in names for history in ["small", "big"] if not os.path.exists(f"{kept[n]}/{history}")}
        if fills:
            say(f"filling {len(fills)} histories with made-up clips, once for these programs: about a minute")
        jobs = [pool.submit(run.box, f"fill-{n}-{history}", ["/tmp/figures/world.py", "fill", n, history], fast | other, [n], True) for (_, history), n in fills.items()]
        if "pictures" in kept:
            say("reading 36 pictures")
            run.box("right", ["/tmp/figures/pictures.py", "right", str(max(len(fast | other) // 2, 1))], fast | other)
        if not all([j.result() for j in jobs]):
            want = ["histories"]

        if want and "pictures" not in kept:
            return run
        with open(f"/tmp/yobu-figures-{os.getuid()}.lock", "w") as alone:
            try:
                fcntl.flock(alone, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                say("waiting for another scripts/figures.sh that measures times")
                fcntl.flock(alone, fcntl.LOCK_EX)
            if not want:
                say("times, nothing beside them")
                times(run, names, quick, fast, say)
                # Waiting costs no processor time: beside the reading, but on other cores. Of the processor the README was written on, the
                # second group has the higher clock and reads in 3.4 to 3.5 s, the first in 3.6 to 3.8 s.
                say("memory" + ("" if quick else " and wake-ups"))
                how = ["1", "no"] if quick else ["4", "minute"]
                jobs = [pool.submit(run.box, f"rest-{n}-{unit}", ["/tmp/figures/world.py", "rest", n, unit, *how], fast, [n]) for n in names for unit in ["readme", "unit"]]
            if "pictures" in kept:
                say("reading eleven 4K pictures, one at a time")
                run.box("slow", ["/tmp/figures/pictures.py", "slow", "2"], other, seconds=1800)
            for j in jobs:
                j.result()
    return run


def calm_values(f, run, name):
    """What was found for a figure while others left the machine alone, when that is half of it or more. Otherwise all of it, and that it is not to be trusted."""
    found = [f.pick(v) for v in run.found.get((name, f.found), [])]
    hindered = [much for what, much in run.found.get((name, "hindered"), []) if what == f.found]
    calm = [v for v, much in zip(found, hindered) if much < 1]
    return (calm, False) if calm and 2 * len(calm) >= len(found) else (found, bool(hindered))


def judge(f, run, names, quick):
    """What was found for a figure, its value for each of the programs, the limit, a verdict and a remark. Nothing when it was not measured. Others can only
    make things slower: what holds although they did holds. But when the old programs were slowed down, nobody knows whether the new ones are as quick as those."""
    values = {n: calm_values(f, run, n) for n in names}
    got = {n: v for n, (v, _) in values.items()}
    if not all(got.values()):
        return None
    now, loose, remark = {n: f.take(v) for n, v in got.items()}, LOOSE if quick else 1, ", disturbed" if values["new"][1] else ""
    own = ([f.said + f.noise[0] * loose] if f.said is not None else []) + ([f.most] if f.most is not None else [])
    limit = min(own + ([now["old"] + f.noise[1] * loose] if "old" in now else []), default=None)
    if limit is None:
        verdict = NOT_COMPARED
    elif now["new"] <= limit:
        # Without old ones that others left alone, only the README tells, or that the old ones cannot have been that much better.
        verdict = HOLDS if own or not values["old"][1] or now["new"] <= f.noise[1] * loose else TOO_BUSY
    else:
        verdict = TOO_BUSY if values["new"][1] else BROKEN
        remark = ", the old too" if "old" in now and own and now["old"] > min(own) else ""
    return got, now, limit, verdict, remark


def times(run, names, quick, on, say):
    """What is about time. What does not hold is measured once more and counts as broken only when it does not hold again."""
    patience, rounds, openings, colds, *stages = QUICK if quick else FULL
    how = ["/tmp/figures/world.py", "times", patience, rounds, openings, colds]
    if not run.box("times", how + ["all"] + stages, on, seconds=3600):
        return
    bad = {f.found: STAGES.get(f.found, "look") for f in FIGURES if (j := judge(f, run, names, quick)) and j[3] in (BROKEN, TOO_BUSY)}
    if not bad:
        return
    say("measuring again what does not hold: " + ", ".join(f.name for f in FIGURES if f.found in bad))
    again = Run(run.names, run.kept, run.gpu, run.out + "/again")
    run.twice = sorted(f.name for f in FIGURES if f.found in bad)
    good = again.box("times", how + [",".join(bad)] + [s for s in stages if s in bad.values()], on, seconds=3600)
    run.failed += again.failed
    if good:
        for n in names:
            for figure in bad:
                run.found[n, figure] = again.found[n, figure]
            run.found[n, "hindered"] = [x for x in run.found[n, "hindered"] if x[0] not in bad] + [x for x in again.found[n, "hindered"] if x[0] in bad]


def amount(f, v):
    return f"{v:,.{0 if v >= 100 else 1 if v >= 10 else 2}f}" + (" " + f.unit if f.unit else "")


def main():
    parser = argparse.ArgumentParser(prog="scripts/figures.sh", description="Measures Yobu against README.md, and new programs against old ones.")
    parser.add_argument("new", help="folder with built programs, such as build")
    parser.add_argument("old", nargs="?", help="folder with older ones to compare with")
    parser.add_argument("--quick", action="store_true", help="two to five minutes; leaves the slow figures out")
    args = parser.parse_args()
    for stop in signal.SIGINT, signal.SIGTERM:
        signal.signal(stop, lambda *_: os._exit(130))  # the sandboxes end with this program
    readme()
    units()
    os.makedirs(work + "/kept", exist_ok=True)
    mine = open(work + "/lock", "w")
    try:
        fcntl.flock(mine, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit("scripts/figures.sh is running in this folder already")
    shutil.rmtree(work + "/programs", True)
    names = ["old", "new"] if args.old else ["new"]
    for n in names:
        programs(getattr(args, n), n)
    began, load = time.monotonic(), os.getloadavg()[0]
    run = measure(names, args.quick, lambda text: print(f"[{time.monotonic() - began:4.0f} s] {text}", file=sys.stderr, flush=True))
    table(run, names, args.quick)
    print(f"{time.monotonic() - began:.0f} s; load of the machine {load:.0f} before and {os.getloadavg()[0]:.0f} after, {os.cpu_count()} processors.")
    sys.exit(1 if run.failed or run.broken else 2 if run.busy else 0)


def table(run, names, quick):
    rows, run.broken, run.busy, values = [], [], [], {}
    for f in FIGURES:
        result = judge(f, run, names, quick)
        if quick and f.slow:
            rows.append([f.name, f.words, "", "", "", "", "left out"])
        elif not result:
            rows.append([f.name, f.words, "", "", "", "", "NOT MEASURED"])
            run.broken.append(f.name)
        else:
            got, now, limit, verdict, remark = result
            spread = "" if f.take is wrong else " to ".join(amount(f, x).removesuffix(" " + f.unit) for x in quarters(got["new"]))
            rows.append([f.name, f.words, amount(f, now["old"]) if "old" in now else "", amount(f, now["new"]), spread, "" if limit is None else amount(f, limit), verdict + remark])
            values[f.name] = {"now": now, "all": got, "readme": f.said, "limit": limit, "verdict": verdict + remark}
            if verdict == TOO_BUSY:
                run.busy.append(f.name)
            elif verdict == BROKEN:
                run.broken.append(f.name)
    size = {n: {x: weight(f"{work}/programs/{n}/{x}") for x in os.listdir(f"{work}/programs/{n}")} for n in names}
    for x in sorted(set().union(*size.values())):
        rows.append(["Size of " + x, "", f"{size['old'][x]:.2f} MB" if x in size.get("old", {}) else "", f"{size['new'][x]:.2f} MB" if x in size["new"] else "gone", "", "", ""])
    json.dump({"figures": values, "failed": run.failed}, open(work + "/last.json", "w"))
    head = ["", "README", "old", "new", "middle half of new", "limit", ""]
    rows = [head] + rows if "old" in names else [r[:2] + r[3:] for r in [head] + rows]
    wide = [max(len(r[i]) for r in rows) for i in range(len(rows[0]))]
    print()
    for r in rows:
        print("  ".join(c.ljust(w) if i == 0 else c.rjust(w) if i < len(r) - 1 else c for i, (c, w) in enumerate(zip(r, wide))).rstrip())
    print()
    screen = run.found.get(("", "screen"))
    if screen:
        print(f"Screen: {screen[0]} of a nested Hyprland, GPU {run.gpu}.")
        print("Memory is PSS, the README's measure, of every process of Yobu alive at that moment, plugins too, all together; private is what is theirs alone.")
        print("Yobu is started as it was for the README, and as installed: as its systemd units start it, without pages of 2 MB for the daemon.")
    for what, found in [("waiting", "unit waiting"), ("with the shelf open", "unit open"), ("closed for a minute", "unit closed")]:
        for n in names:
            if run.found.get((n, found)):
                print(f"Memory {what}, {n}, as installed: " + ", ".join(f"{p} {mb:.1f} MB" for p, mb in run.found[n, found][-1][2].items()))
    if run.found.get(("new", "wrong in 4K")):
        print(f"Characters in a 4K screenshot: {statistics.fmean(v[1] for v in run.found['new', 'wrong in 4K'] if v[2].startswith('4k')):,.0f} on average.")
    if run.twice:
        print("Did not hold at first and was measured again: " + "; ".join(run.twice) + ".")
    if any("disturbed" in v["verdict"] for v in values.values()):
        print("Disturbed: other programs were in the way for more than half of it. Without them it is no slower than this.")
    if "old" not in names:
        print("Not compared: README.md says nothing about it. Give a folder with older programs.")
    for f in dict.fromkeys(run.failed):
        print("FAILED:", f)
    if run.broken:
        print("Not passed: " + "; ".join(run.broken))
    if run.busy:
        print("Not known, because other programs were in the way the whole time: " + "; ".join(run.busy) + ". Measure it when they are done.")


def weight(path):
    """Size in MB, of a folder with all that is in it."""
    return sum(os.path.getsize(os.path.join(d, f)) for d, _, files in os.walk(path) for f in files) / 1e6 if os.path.isdir(path) else os.path.getsize(path) / 1e6


def quarters(v):
    if len(v) < 4:
        return min(v), max(v)
    q = statistics.quantiles(v, n=4, method="inclusive")
    return q[0], q[2]


if __name__ == "__main__":
    main()
