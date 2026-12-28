#!/usr/bin/env python3
"""Asks the real systemd of the person for what the daemon asks it when an application is started, and looks at what comes of it.

scripts/e2e/apps.py checks with a made-up systemd that the daemon asks for exactly `apps.unit(...)`. This checks that the real one then starts
a program as if it had done so itself: with none of the limits of systemd/yobu.service, alive without who asked for it, with its words as they
are, and without a line in the journal. Run it by hand after a change of start.blood, of the service or of systemd:

    python3 -I scripts/start-check.py

It starts only itself, in units called yobu-trial-*, waits for them and leaves none. It writes nothing but files in a temporary folder."""
import json, os, re, statistics, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.realpath(__file__))
SELF = os.path.realpath(__file__)
sys.path.insert(0, HERE + "/e2e")
import apps

NAME, PATH = "org.freedesktop.systemd1", "/org/freedesktop/systemd1"
RUN = f"yobu-trial-{os.getpid()}"
PYTHON = os.path.realpath(sys.executable)


def probe(file, does="", seconds="0", *_words):
    """The program that is started: writes down what it is, then stays, or leaves a child behind that does."""
    status = dict(line.split(":", 1) for line in open("/proc/self/status").read().splitlines() if ":" in line)
    limits = open("/proc/self/limits").read()
    group = open("/proc/self/cgroup").read().strip().rsplit("::", 1)[1]
    inside = {}
    for name in ("memory.max", "memory.high", "memory.swap.max", "pids.max", "cpu.weight"):
        try:
            inside[name] = open(f"/sys/fs/cgroup{group}/{name}").read().strip()
        except OSError:
            inside[name] = "none"
    umask = os.umask(0)
    os.umask(umask)
    fds = sorted(re.sub(r"[0-9]+", "N", os.readlink(f"/proc/self/fd/{fd}")) for fd in os.listdir("/proc/self/fd") if os.path.exists(f"/proc/self/fd/{fd}"))
    import mmap, socket
    may = {}
    for what, attempt in (("inet", lambda: socket.socket(socket.AF_INET).close()), ("write and run memory", lambda: mmap.mmap(-1, 4096, prot=7).close())):
        try:
            attempt()
            may[what] = True
        except OSError:
            may[what] = False
    said = {
        "ran": time.monotonic_ns(), "words": sys.argv[2:], "folder": os.getcwd(), "unit": group.rsplit("/", 1)[1], "slice": group.rsplit("/", 2)[1], "environment": dict(os.environ),
        "same": {"umask": umask, "nice": os.nice(0), "descriptors": fds, "limits": limits, "home can be written": os.access(os.path.expanduser("~"), os.W_OK), **may, **inside,
                 **{f: open(f"/proc/self/{f}").read().strip() for f in ("oom_score_adj", "timerslack_ns", "coredump_filter", "personality")},
                 **{k: status[k].strip() for k in ("NoNewPrivs", "Seccomp", "Seccomp_filters", "CapEff", "CapBnd", "SigBlk", "SigIgn", "THP_enabled", "Speculation_Store_Bypass") if k in status}}}
    with open(file + ".new", "w") as f:
        json.dump(said, f)
    os.rename(file + ".new", file)
    if does == "leave" and os.fork():
        return
    time.sleep(float(seconds))


def call(unit, given, listen=True):
    """As start.blood does it: Subscribe, the call, the word of its job, Unsubscribe. Answers when it was asked, how the job ended, or why it was refused, and after how many ms."""
    from gi.repository import Gio, GLib
    bus, loop, ends = Gio.bus_get_sync(Gio.BusType.SESSION), GLib.MainLoop(), []

    def ask(method, args=None):
        return bus.call_sync(NAME, PATH, NAME + ".Manager", method, args, None, 0, 5000, None)

    def heard(_bus, _sender, _path, _iface, _name, args):
        if args[2] == unit:
            ends.append(args[3])
            loop.quit()
    if listen:
        ask("Subscribe")
    bus.signal_subscribe(NAME, NAME + ".Manager", "JobRemoved", PATH, None, 0, heard)
    began = time.monotonic_ns()
    try:
        ask("StartTransientUnit", GLib.Variant("(ssa(sv)a(sa(sv)))", (unit, "fail", [(k, GLib.Variant(apps.TYPES[k], v)) for k, v in given.items()], [])))
    except GLib.Error as e:
        return began, "refused: " + e.message, 0
    GLib.timeout_add(3000, loop.quit)
    if not ends:
        loop.run()
    took = (time.monotonic_ns() - began) / 1e6
    if listen:
        ask("Unsubscribe")
    return began, ends[0] if ends else "no word", took


def limits():
    """The lines of systemd/yobu.service that hold the daemon in, for systemd-run. Its runtime folder is another one: that of the running Yobu is not touched."""
    lines = open(HERE + "/../systemd/yobu.service").read().split("[Service]")[1].split("[Install]")[0].splitlines()
    given = [line for line in lines if "=" in line and not line.startswith(("#", "Exec", "Type=", "Restart", "RuntimeDirectory=", "ReadWritePaths="))]
    assert any(line == "NoNewPrivileges=true" for line in given) and len(given) > 10
    return given + ["RuntimeDirectory=" + RUN, "Nice=5", "UMask=0077", "OOMScoreAdjust=300", "TasksMax=64", "MemoryMax=400M"]


def ok(what, good, seen=""):
    print(("ok      " if good else "FAILED  ") + what, "" if good else f"\n        {seen}")
    ok.bad += not good


ok.bad = 0


def units():
    out = subprocess.run(["systemctl", "--user", "list-units", "--all", "--plain", "--no-legend", RUN + "*"], capture_output=True, text=True).stdout
    return [line.split()[0] for line in out.splitlines()]


def read(file, seconds=5):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if os.path.exists(file):
            return json.load(open(file))
        time.sleep(0.01)
    return None


def run(unit, *command, more=(), how=()):
    """A program that systemd starts by itself, with these properties. Waits until it is done."""
    return subprocess.run(["systemd-run", "--user", "--quiet", "--collect", "--wait", *how, "--unit=" + unit, *(f"--property={p}" for p in more), *command], capture_output=True, text=True)


def main():
    folder = tempfile.mkdtemp(prefix="yobu-trial-")
    count = 0

    def words(name, *more):
        return [PYTHON, "-I", SELF, "probe", f"{folder}/{name}", *more]

    def start(name, *more, title="Made up", **how):
        nonlocal count
        count += 1
        unit = f"{RUN}-{count}.service"
        return unit, call(unit, apps.unit(title, PYTHON, words(name, *more), **how))

    try:
        # The one that asks is held in like the daemon, and ends right after that.
        asks = f"{RUN}-asks.service"
        held = run(asks, PYTHON, "-I", SELF, "held", folder, RUN + "-app.service", more=[*limits(), "ReadWritePaths=" + folder], how=["--pipe"])
        ok("who is held in like the daemon can start one", held.stdout.strip() == "done", held)
        run(RUN + "-plain.service", *words("plain"), more=["Slice=app.slice", "IgnoreSIGPIPE=no"])
        daemon, app, plain = (read(f"{folder}/{name}") for name in ("daemon", "app", "plain"))
        ok("the one that asks is held in", daemon["same"]["NoNewPrivs"] == "1" and not daemon["same"]["inet"] and not daemon["same"]["home can be written"], daemon["same"])
        other = {k: (v, plain["same"][k]) for k, v in app["same"].items() if v != plain["same"][k]}
        ok(f"what it started has none of that: {len(app['same'])} things are as systemd gives them to its own", not other, other)
        differ = [k for k, v in daemon["same"].items() if v != app["same"][k]]
        ok(f"though the daemon has {len(differ)} of them otherwise", len(differ) > 6, differ)
        own = {"INVOCATION_ID", "SYSTEMD_EXEC_PID", "JOURNAL_STREAM", "MANAGERPID", "MANAGERPIDFDID"}
        names = lambda x: set(x["environment"]) - own
        ok("nor has it a variable of the daemon's", names(app) - names(plain) == {"XDG_ACTIVATION_TOKEN", "DESKTOP_STARTUP_ID"} and names(plain) <= names(app) and "BLOOD_THREADS" in names(daemon), names(app) ^ names(plain))
        ok("it is in a unit of its own in the slice for applications", (app["unit"], app["slice"]) == (RUN + "-app.service", "app.slice"), app)
        ok("and lives on when who asked is gone", asks not in units() and RUN + "-app.service" in units(), units())
        subprocess.run(["systemctl", "--user", "stop", RUN + "-app.service"])

        odd = ["stay", "0", "%h", "$HOME", "${HOME}", "$$", "two\nlines", " ; id", "`id`", "$(id)", "", "-x", "@@u", "ş", "x" * 100000]
        unit, (_, how, _) = start("words", *odd, title="100% $HOME %h", folder=folder)
        got = read(f"{folder}/words")
        ok("its words come as they are", how == "done" and got["words"][1:] == odd and got["folder"] == folder, (how, got and got["words"]))

        unit, (_, how, _) = start("leaves", "leave", "2")
        time.sleep(0.4)
        ok("one that leaves a child behind and ends takes nothing along", how == "done" and unit in units(), (how, units()))
        time.sleep(2.2)
        ok("and its unit goes with the last of them", unit not in units(), units())

        open(folder + "/text", "w").write("no program")
        os.chmod(folder + "/text", 0o755)
        for what, path, more in (("a program that is not there", folder + "/nothing", {}), ("a folder", folder, {}), ("a file that no system can run", folder + "/text", {}), ("a folder to work in that is not there", PYTHON, {"folder": folder + "/none"})):
            count += 1
            unit = f"{RUN}-{count}.service"
            _, how, _ = call(unit, apps.unit("Made up", path, [path, "-c", ""], **more))
            time.sleep(0.05)
            ok(f"{what} is told", how == "failed" and unit not in units(), (how, units()))
        unit = f"{RUN}-word.service"
        _, how, _ = call(unit, apps.unit("Made up", PYTHON, words("quiet")), listen=False)
        ok("without Subscribe this systemd says" + (" the same" if how == "done" else " nothing"), how in ("done", "no word"), how)

        asked, done = [], []
        for n in range(10):
            _, (began, how, took) = start(f"time{n}", title="a marker in a title")
            asked.append((read(f"{folder}/time{n}")["ran"] - began) / 1e6)
            done.append(took)
        ok("ten one after the other", len(done) == 10)
        print(f"        from the call to its word \"done\": median {statistics.median(done):.1f} ms, most {max(done):.1f}; to the first line of the program, which is Python here: median {statistics.median(asked):.1f} ms")
        time.sleep(1)
        journal = subprocess.run(["journalctl", "--user", "--quiet", "--no-pager", "--output=cat", "--since=-60s", "--priority=debug", f"USER_UNIT={unit_of(count)}", "+", f"_SYSTEMD_USER_UNIT={unit_of(count)}"], capture_output=True, text=True).stdout
        ok("a start that goes well leaves no line in the journal", journal == "", journal)
    finally:
        time.sleep(0.3)
        for unit in units():
            subprocess.run(["systemctl", "--user", "stop", unit])
        left = units()
        for name in os.listdir(folder):
            os.remove(f"{folder}/{name}")
        os.rmdir(folder)
        ok("nothing is left of all this", left == [], left)
    print("all is well" if not ok.bad else f"{ok.bad} FAILED")
    return 1 if ok.bad else 0


def unit_of(count):
    return f"{RUN}-{count}.service"


if __name__ == "__main__":
    if sys.argv[1:2] == ["probe"]:
        probe(*sys.argv[2:])
    elif sys.argv[1:2] == ["held"]:
        # In the unit that stands for the daemon: what it is itself, then the call.
        subprocess.run([PYTHON, "-I", SELF, "probe", sys.argv[2] + "/daemon"])
        print(call(sys.argv[3], apps.unit("Made up", PYTHON, [PYTHON, "-I", SELF, "probe", sys.argv[2] + "/app", "stay", "20"], token="made-up"))[1])
    else:
        sys.exit(main())
