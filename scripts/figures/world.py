"""What scripts/figures.py runs inside its sandbox: a nested Hyprland, a bus and a keyring of its own, and Yobu in it with
made-up clips. What it finds goes to /tmp/out/<name>.jsonl, one list a line: [program, figure, value]."""
import ctypes, json, os, shutil, signal, socket, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import clips, wayland

RUN, SCREEN, HZ = "/tmp/run", "FIGURES", 165
SOCKET, MARK = RUN + "/yobu/control.sock", "YOBU_FIGURES"
KEYS = [38, 50, 30, 25, 31, 46]  # l m a p s c
PICTURES = [30, 25]  # a and p find pictures that the shelf has not shown yet and that fade in, the others text and code
BACKSPACE = 14
GPU_ENV = dict(os.environ, WLR_RENDERER="gles2", WLR_RENDER_DRM_DEVICE=os.environ.get("GPU", ""))
libc = ctypes.CDLL(None)
LOG = open("/tmp/out/world.log", "a")
OUT = open(f"/tmp/out/{'-'.join(sys.argv[1:3])}.jsonl", "a") if sys.argv[1:2] != ["systemd"] else None

COMPOSITOR = """
hl.monitor({ output = "", mode = "1920x1080@60", position = "0x0", scale = 1 })
hl.monitor({ output = "%s", mode = "5120x2160@%d", position = "3000x0", scale = 1 })
hl.config({
  misc = { disable_hyprland_logo = true, disable_splash_rendering = true, force_default_wallpaper = 0, background_color = 0x336699 },
  animations = { enabled = false },
  xwayland = { enabled = false },
  decoration = { blur = { enabled = true, size = 8, passes = 2 } },
})
hl.layer_rule({ name = "yobu-blur", match = { namespace = "^yobu.*$" }, blur = true, ignore_alpha = 0.1 })
""" % (SCREEN, HZ)
SETTINGS = """edge = "bottom"
max_unpinned_items = %d
soft_budget_mib = 512
theme_source = "builtin"
[vision]
enabled = %s
"""
BUS = """<busconfig><type>session</type><listen>unix:path=/tmp/run/bus</listen><auth>EXTERNAL</auth><policy context="default">
<allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>"""


kept_back = None  # what is found while a list, until it is known whether other programs disturbed it


def tell(program, figure, value):
    if kept_back is not None:
        kept_back.append((program, figure, value))
    else:
        print(json.dumps([program, figure, value]), file=OUT, flush=True)


def until(what, test, seconds=60.0):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        got = test()
        if got:
            return got
        time.sleep(0.005)
    sys.exit(f"{what}: not after {seconds:.0f} s")


# The world.
def no_rights():
    """The right to look into other processes is this script's alone."""
    libc.prctl(47, 4, 0, 0, 0)


def start(*args, **more):
    return subprocess.Popen(args, stdout=LOG, stderr=LOG, preexec_fn=no_rights, **more)


def hyprctl(*args):
    return subprocess.run(["hyprctl", *args], capture_output=True, text=True).stdout


def asked(what):
    """What Hyprland says about it. Nothing when it has no time to answer."""
    try:
        return json.loads(hyprctl(what, "-j"))
    except ValueError:
        return []


def compositor():
    """A headless compositor hosts the nested Hyprland, which has one screen of 5120x2160 at 165 Hz."""
    open("/tmp/hypr.lua", "w").write(COMPOSITOR)
    host = start("/tmp/host", "host", env=GPU_ENV)
    until("the host is there", lambda: host.poll() is not None or os.path.exists(RUN + "/host"))
    alone = {"HYPRLAND_NO_" + x: "1" for x in ["SD_VARS", "SD_NOTIFY", "SD_TARGET", "CRASHREPORTER"]}
    nested = start("Hyprland", "--config", "/tmp/hypr.lua", env=os.environ | alone | {"WAYLAND_DISPLAY": "host"})

    def there():
        if nested.poll() is not None:
            sys.exit("the nested compositor does not start")
        found = [d for d in os.listdir(RUN + "/hypr") if os.path.exists(f"{RUN}/hypr/{d}/.socket.sock")] if os.path.exists(RUN + "/hypr") else []
        return found and found[0]

    os.environ["HYPRLAND_INSTANCE_SIGNATURE"] = until("the nested Hyprland starts", there)
    os.environ["XDG_CURRENT_DESKTOP"] = "Hyprland"
    os.environ["WAYLAND_DISPLAY"] = until("it answers", lambda: next((x["wl_socket"] for x in asked("instances")), None))
    until("it has a screen of its own", lambda: "ok" in hyprctl("output", "create", "headless", SCREEN) or SCREEN in [m["name"] for m in asked("monitors")])
    until("it is there", lambda: SCREEN in [m["name"] for m in asked("monitors")])
    hyprctl("eval", 'hl.monitor({ output = "WAYLAND-1", disabled = true })')
    seen = until("that is the only one", lambda: (lambda m: len(m) == 1 and m[0])(asked("monitors")))
    hyprctl("dispatch", f'hl.dsp.focus({{ monitor = "{SCREEN}" }})')
    tell("", "screen", f"{seen['width']}x{seen['height']} at {seen['refreshRate']:.0f} Hz")


def world():
    os.makedirs(RUN + "/yobu", 0o700)
    open("/tmp/bus.conf", "w").write(BUS)
    start("dbus-daemon", "--config-file=/tmp/bus.conf", "--nofork", "--nopidfile")
    until("the bus is up", lambda: os.path.exists(RUN + "/bus"))
    keyring = start("gnome-keyring-daemon", "--unlock", "--foreground", "--components=secrets", stdin=subprocess.PIPE)
    keyring.stdin.write(b"made-up password")
    keyring.stdin.close()
    key = open("/tmp/kept/key", "rb").read()
    until("the keyring keeps the key", lambda: subprocess.run(["secret-tool", "store", "--label=made up", "service", "dev.yobu.database", "username", "sqlcipher"],
                                                              input=key, stderr=LOG, preexec_fn=no_rights).returncode == 0)
    start("python3", "-I", os.path.abspath(__file__), "systemd")
    compositor()
    screen = wayland.Client()
    screen.hands()
    screen.clipboard()
    # Another window, so that there is one to come from and to go back to.
    start("foot", "-a", "other", "sh", "-c", "sleep 100000")
    until("another window has the focus", lambda: '"other"' in hyprctl("activewindow", "-j"))
    point(screen, 5000, 300)
    for name in os.environ["PROGRAMS"].split():
        shutil.copytree(f"/tmp/programs/{name}", f"/tmp/{name}")
    return screen


def point(screen, x, y):
    hyprctl("dispatch", f"hl.dsp.cursor.move({{ x = {x}, y = {y} }})")
    screen.move(1, 0)
    screen.move(-1, 0)
    screen.sync()


def systemd():
    """Stands in for the systemd of the person: StartUnit starts the shelf of the program that is being measured."""
    from gi.repository import Gio, GLib
    signal.signal(signal.SIGCHLD, signal.SIG_IGN)
    node = Gio.DBusNodeInfo.new_for_xml('<node><interface name="org.freedesktop.systemd1.Manager"><method name="StartUnit"><arg type="s" direction="in"/>'
                                        '<arg type="s" direction="in"/><arg type="o" direction="out"/></method></interface></node>')

    def call(bus, sender, path, name, method, args, answer):
        program, env = json.load(open("/tmp/shelf.json"))
        subprocess.Popen([program], env=env, stdout=LOG, stderr=LOG)
        answer.return_value(GLib.Variant("(o)", ("/org/freedesktop/systemd1/job/1",)))

    Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.systemd1", 0, lambda bus, _: bus.register_object("/org/freedesktop/systemd1", node.interfaces[0], call), None, None)
    GLib.MainLoop().run()


# Yobu.
class Line:
    """A connection to the daemon."""

    def __init__(self, attach=False):
        self.s = socket.socket(socket.AF_UNIX)
        self.s.settimeout(60)
        self.s.connect(SOCKET)
        self.f = self.s.makefile("rb")
        if attach:
            self.ask("attach", role="shelf")

    def raw(self, method, **params):
        self.s.sendall(json.dumps({"method": method, "params": params}).encode() + b"\n")
        return self.f.readline()

    def ask(self, method, **params):
        got = json.loads(self.raw(method, **params))
        while "event" in got:
            got = json.loads(self.f.readline())
        if not got["ok"]:
            sys.exit(f"the daemon refuses {method}: {got['error']}")
        return got["data"]

    def close(self):
        self.f.close()
        self.s.close()


def once(method, **params):
    """One request over a connection of its own."""
    line = Line()
    got = line.raw(method, **params)
    line.close()
    return got


class Yobu:
    """One of the programs with a history of its own. `unit`: started as its systemd unit does, or as when the README was written."""

    def __init__(self, name, history, vision=True, unit=True):
        self.name, self.bin, self.home, self.history = name, f"/tmp/{name}", f"/tmp/homes/{name}/{history}", history
        self.data = self.home + "/.local/share/yobu"
        if not os.path.exists(self.home):
            os.makedirs(self.home + "/.config/yobu")
            if os.path.exists(f"/tmp/kept/{name}/{history}"):
                shutil.copytree(f"/tmp/kept/{name}/{history}", self.data)
        open(self.home + "/.config/yobu/config.toml", "w").write(SETTINGS % (5000 if history == "big" else 2000, str(vision).lower()))
        self.env = {**{k: v for k, v in os.environ.items() if k not in ["GPU", "PROGRAMS"]}, "HOME": self.home, MARK: "1"}
        trim = {"MALLOC_TRIM_THRESHOLD_": "131072"}
        json.dump([self.bin + "/yobu-shelf", self.env if unit else self.env | trim], open("/tmp/shelf.json", "w"))
        self.how = self.env | trim | ({"BLOOD_THREADS": "2"} if unit else {})
        self.unit = unit
        self.start()

    def start(self):
        def like_the_unit():
            no_rights()
            if self.unit:
                libc.prctl(41, 1, 0, 0, 0)  # MemoryTHP=disable

        self.daemon = subprocess.Popen([self.bin + "/yobu", "daemon"], env=self.how, stdout=LOG, stderr=LOG, preexec_fn=like_the_unit)
        self.line = until("the daemon answers with its history on the disk", self.answers, 60)

    def answers(self):
        if self.daemon.poll() is not None:
            sys.exit(f"the daemon of {self.name} ended by itself")
        try:
            line = Line()
            if not json.loads(line.raw("status"))["data"]["memoryOnly"]:
                return line
            line.close()
        except (OSError, ValueError):
            pass

    def toggle(self):
        os.posix_spawn(self.bin + "/yobu", ["yobu", "toggle"], self.env)

    def shelf(self):
        return next((p for p in alive() if name_of(p) == "yobu-shelf"), None)

    def end_shelf(self):
        p = self.shelf()
        if p:
            os.kill(p, signal.SIGTERM)
            until("the shelf ends", lambda: not self.shelf())

    def quiet(self):
        """Nothing waits for the lens."""
        until("the lens is done", lambda: (lambda v: v["queued"] + v["running"] == 0)(self.line.ask("status")["vision"]), 600)
        until("the lens is gone", lambda: all(name_of(p) != "yobu-lens" for p in alive()))

    def stop(self, how=signal.SIGTERM):
        self.end_shelf()
        self.line.close()
        self.daemon.send_signal(how)
        self.daemon.wait(20)


# What belongs to Yobu: programs from its folder or its plugins', what those started, and what has the mark they were started with.
def name_of(p):
    """yobu-shelf, or plugins/emoji/run, or bwrap for a program that is not Yobu's own."""
    try:
        where = os.readlink(f"/proc/{p}/exe")
    except OSError:
        return "?"
    return where.split("/", 3)[3] if where.startswith(("/tmp/new/", "/tmp/old/")) else os.path.basename(where)


def alive():
    parent, own = {}, set()
    for p in map(int, filter(str.isdigit, os.listdir("/proc"))):
        try:
            state = open(f"/proc/{p}/stat").read().rsplit(")", 1)[1].split()
            if state[0] in "ZX":
                continue
            parent[p] = int(state[1])
            if os.readlink(f"/proc/{p}/exe").startswith(("/tmp/new/", "/tmp/old/", "/tmp/homes/")) or f"{MARK}=1".encode() in open(f"/proc/{p}/environ", "rb").read().split(b"\0"):
                own.add(p)
        except OSError:
            pass
    more = True
    while more:
        more = {p for p, q in parent.items() if q in own and p not in own}
        own |= more
    return sorted(own)


def memory():
    """All processes of Yobu together, in MB: their share of what they hold (PSS), and what is theirs alone and of no file."""
    pss = private = 0
    parts = {}
    for p in alive():
        try:
            of = {l.split()[0][:-1]: int(l.split()[1]) / 1024 for l in open(f"/proc/{p}/smaps_rollup").readlines()[1:]}
        except OSError:
            continue
        pss += of["Pss"]
        private += of["Anonymous"]
        parts[name_of(p)] = parts.get(name_of(p), 0) + of["Pss"]
    return pss, private, parts


def cpu():
    """Processor time of Yobu so far, in ms, with that of the processes it started and saw end."""
    s = 0
    for p in alive():
        s += time.clock_gettime(~p << 3 | 2) * 1000
        s += sum(map(int, open(f"/proc/{p}/stat").read().rsplit(")", 1)[1].split()[13:15])) * 1000 / os.sysconf("SC_CLK_TCK")
    return s


def wakes():
    """How often each thread of Yobu has gone to sleep and been woken."""
    got = {}
    for p in alive():
        for t in os.listdir(f"/proc/{p}/task"):
            try:
                got[p, t] = next(int(l.split()[1]) for l in open(f"/proc/{p}/task/{t}/status") if l.startswith("voluntary"))
            except OSError:
                pass
    return got


def woken(before, seconds):
    """Wake-ups in a minute since `before`."""
    return sum(n - before.get(t, 0) for t, n in wakes().items()) * 60 / seconds


# The histories.
def copy(screen, line, mime, data):
    """One clip onto the clipboard, until the daemon has taken it and says that the history has changed."""
    screen.taken = False
    screen.copy(mime, data)
    end = time.monotonic() + 20
    while time.monotonic() < end:
        if line.s in screen.read(1000, [line.s]):
            line.f.readline()
            if screen.taken:
                return
    sys.exit("the daemon does not take a clip")


def fill(name, history):
    """A history made by the program itself: every clip copied for it, and the pictures read by its lens."""
    screen = world()
    what = {"small": clips.small, "big": clips.big}[history]()
    y = Yobu(name, history)
    line = Line(attach=True)
    for mime, data in what:
        copy(screen, line, mime, data)
    if history == "big":
        for item in y.line.ask("query", query="", limit=100)["items"][::20]:
            y.line.ask("action", id=item["id"], action="favorite")
    line.close()
    y.quiet()
    got, want = y.line.ask("status"), len({d for _, d in what})
    if got["items"] != want:
        sys.exit(f"{got['items']} of {want} clips were kept")
    tell(name, "filled " + history, [got["items"], got["bytes"]])
    y.stop()
    shutil.copytree(y.data, f"/tmp/kept/{name}/{history}.part")
    os.rename(f"/tmp/kept/{name}/{history}.part", f"/tmp/kept/{name}/{history}")


# The figures about time.
def late(changes):
    """Pictures missed between the first change and 70 % of the way to the last, where a movement may slow down until it rests."""
    end = changes[0] + (changes[-1] - changes[0]) * 0.7
    going = [t for t in changes if t <= end]
    return sum(max(round((b - a) * HZ / 1000) - 1, 0) for a, b in zip(going, going[1:]))


def look(y, screen, times, colds):
    """Opening, closing, searching and scrolling, as the pictures of the compositor show them."""
    fingers = scroller()

    def see(what, x, y_, w, h, ms, act, before=float("inf")):
        """When something changed there: the first and the last time, and how many pictures were late. The end of the time it had when nothing did."""
        changes = [t for t in screen.watch(SCREEN, x, y_, w, h, ms, act) if t < before] or [ms]
        for name, value in ("first", changes[0]), ("last", changes[-1]), ("late", late(changes)):
            tell(y.name, f"{what} {name}", value)
        return changes[-1]

    time.sleep(1.2)
    y.toggle()
    until("the shelf is there", y.shelf)
    time.sleep(1.2)
    y.toggle()
    time.sleep(0.6)
    for _ in range(times):
        see("opening", 600, 1500, 4, 660, 480, y.toggle)
        see("closing", 600, 1500, 4, 660, 380, y.toggle)
    y.toggle()
    time.sleep(0.8)
    for key in KEYS:
        last = see("search", 600, 1700, 4, 400, 480, lambda: screen.key(key, True))
        if key in PICTURES:
            tell(y.name, "pictures last", last)
        screen.key(key, False)
        screen.key(BACKSPACE)
        time.sleep(0.3)
    point(screen, 3000 + 2500, 1900)
    time.sleep(0.4)
    for way in [1, -1]:
        see("scrolling", 600, 1900, 1300, 2, 1150, lambda: fingers(way), before=1000)
        time.sleep(0.3)
    point(screen, 5000, 300)
    y.toggle()
    time.sleep(0.6)
    for _ in range(colds):
        y.end_shelf()
        time.sleep(0.3)
        see("cold", 600, 1500, 4, 660, 480, y.toggle)
        y.toggle()
        time.sleep(0.5)


def scroller():
    """Two fingers on a touchpad for a second, from a connection of their own while the first one watches."""
    hand = wayland.Client()
    hand.hands()

    def scroll(way):
        def go():
            for _ in range(125):
                hand.wheel(way * 12)
                time.sleep(0.008)
        threading.Thread(target=go).start()
    return scroll


def big(y, round_):
    """4,258 clips: the newest 100, one letter, and a new copy, each over a new connection."""
    y.stop(signal.SIGKILL)
    y.start()
    time.sleep(0.5)

    def timed(what, n, f):
        for i in range(n):
            t = time.perf_counter()
            f(i)
            tell(y.name, what, (time.perf_counter() - t) * 1000)

    once("query", query="", limit=100)
    timed("newest", 20, lambda i: once("query", query="", limit=100))
    once("query", query="l", limit=100)
    timed("letter", 10, lambda i: once("query", query="lhtfkgsmwb"[i], limit=100))
    for i in range(8):
        text = f"fresh clip {round_} {i} {time.time()}".encode()
        p = subprocess.Popen(["wl-copy", "--type", clips.TEXT], stdin=subprocess.PIPE)
        p.stdin.write(text)
        p.stdin.close()
        t = time.perf_counter()
        while text not in once("query", query="", limit=8):
            if time.perf_counter() - t > 10:
                sys.exit("a new copy is never listed")
        tell(y.name, "copy", (time.perf_counter() - t) * 1000)
        p.wait()


def paste(y, screen, what, pictures):
    """Two pictures of 5 MB put back on the clipboard in turn, until their last byte has arrived."""
    line, ids = Line(attach=True), []
    for data in pictures:
        copy(screen, line, "image/png", data)
        ids.append(y.line.ask("query", query="", limit=1)["items"][0]["id"])
    line.close()
    time.sleep(0.6)
    into = [bytearray(1 << 20)]
    for i in range(12):
        end = time.monotonic() + 0.25
        while time.monotonic() < end:
            screen.read(20)
        line, was = Line(), screen.selection
        time.sleep(0.003)
        t = wayland.now()
        line.s.sendall(json.dumps({"method": "action", "params": {"id": ids[i % 2], "action": "copy"}}).encode() + b"\n")
        while screen.selection == was:
            screen.read(2000)
        fd, size = screen.ask("image/png"), 0
        while got := os.readv(fd, into):
            size += got
        took = wayland.now() - t
        os.close(fd)
        if size != len(pictures[i % 2]):
            sys.exit(f"{size} bytes of {len(pictures[i % 2])} came back")
        tell(y.name, what, took)
        line.f.readline()
        line.close()


def hundred(y, screen, round_):
    """Processor time of all of Yobu for 100 copied texts, until nothing is left to do."""
    line = Line(attach=True)
    y.quiet()
    time.sleep(0.3)
    was = cpu()
    for i in range(100):
        copy(screen, line, clips.TEXT, f"copy {round_} {i}: {clips.WORDS[i % 30]} {' '.join(clips.WORDS[:i % 30])}".encode())
    y.quiet()
    time.sleep(0.5)
    tell(y.name, "processor", cpu() - was)
    line.close()


# Milliseconds this program waits for a processor each time it wants to run: 0.0001 to 0.03 on a machine with some to spare, 1 and more on a full one.
CALM = 0.05


def waits():
    """Nanoseconds waited so far, and how often it ran."""
    return [int(x) for x in open("/proc/self/schedstat").read().split()[1:]] if os.path.exists("/proc/self/schedstat") else [0, time.monotonic_ns()]


def room(patience):
    """Waits until the machine has processors to spare, for at most so many seconds. Returns how many are left."""
    total = lambda: int(open("/proc/pressure/cpu").readline().rsplit("=", 1)[1]) / 1e6 if os.path.exists("/proc/pressure/cpu") else 0
    end = time.monotonic() + patience
    while (left := end - time.monotonic()) > 0:
        was = total()
        time.sleep(0.5)
        if total() - was < 0.5 * 0.25:
            break
    return max(left, 0)


def times(patience, rounds, openings, colds, *stages):
    """Every stage so many times with each program in turn, the short ones twice as often when there is more than one round. What other
    programs disturbed is measured again, three times at most."""
    global kept_back
    screen, names = world(), os.environ["PROGRAMS"].split()
    pictures = [clips.noise(i, 2560, 700) for i in (5, 6)]
    start("/tmp/host", env=GPU_ENV)  # keeps the GPU awake, see there
    time.sleep(1)
    patience, found = float(patience), {s: [] for s in stages}
    rounds = {s: int(rounds) * (2 if int(rounds) > 1 and s != "look" else 1) for s in stages}
    do = {"look": lambda y, n: look(y, screen, int(openings), int(colds)), "big": big, "paste": lambda y, _: paste(y, screen, "paste", pictures),
          "paste-unit": lambda y, _: paste(y, screen, "paste unit", pictures), "hundred": lambda y, n: hundred(y, screen, n)}
    for n in range(max(rounds.values()) + 3):
        for stage in stages:
            if sum(wait < CALM for wait, _ in found[stage]) >= rounds[stage] or n >= rounds[stage] + 3:
                continue
            patience, worst, kept_back = room(patience), 0, []
            for name in names if n % 2 == 0 else names[::-1]:
                was = waits()
                # The big history was measured as the units start Yobu, the others before the units had these settings.
                y = Yobu(name, "big" if stage == "big" else "small", vision=not stage.startswith("paste"), unit=stage not in ["look", "paste"])
                do[stage](y, n)
                y.stop()
                now = waits()
                worst = max(worst, (now[0] - was[0]) / (now[1] - was[1]) / 1e6)
            found[stage].append((worst, kept_back))
            kept_back = None
            tell("", "waited", [stage, worst])
    for stage, tries in found.items():
        for wait, values in sorted(tries, key=lambda t: t[0])[:rounds[stage]]:
            for value in values:
                tell(*value)
            if wait >= CALM:
                for figure in {v[1] for v in values}:
                    tell("", "busy", figure)


# Memory and wake-ups.
def rest(name, how, starts, minute):
    """Memory at rest, with the shelf open, and a minute after it closed. Every start of the program is another chance."""
    world()
    unit, count = how == "unit", int(starts)
    for i in range(-unit, count):
        # When the README was written the shelf found no font caches and made them. An installed one has them: the first start is not counted.
        if not unit:
            shutil.rmtree(f"/tmp/homes/{name}/small/.cache", True)
        y = Yobu(name, "small", unit=unit)
        y.line.close()
        time.sleep(3)
        waiting = memory()
        y.toggle()
        time.sleep(1.5)
        if not y.shelf():
            sys.exit("the shelf does not come")
        # The lens has just made the small pictures and leaves. If it stays, it counts.
        end = time.monotonic() + 3
        while time.monotonic() < end and any(name_of(p) == "yobu-lens" for p in alive()):
            time.sleep(0.05)
        opened = memory()
        y.toggle()
        if i >= 0:
            tell(name, how + " waiting", waiting)
            tell(name, how + " open", opened)
        if i == count - 1 and minute == "minute":
            time.sleep(3)
            was, began = wakes(), time.monotonic()
            time.sleep(50)
            tell(name, how + " closed wakes", woken(was, time.monotonic() - began))
            time.sleep(12)
            tell(name, how + " closed", memory())
            was, began = wakes(), time.monotonic()
            time.sleep(15)
            tell(name, how + " idle wakes", woken(was, time.monotonic() - began))
        else:
            time.sleep(0.5)
        y.line = Line()
        y.stop()


if __name__ == "__main__":
    what, *more = sys.argv[1:]
    {"systemd": systemd, "fill": fill, "times": times, "rest": rest}[what](*more)
