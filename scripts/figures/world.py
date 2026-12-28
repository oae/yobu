"""What scripts/figures.py runs inside its sandbox: a nested Hyprland, a bus and a keyring of its own, and Yobu in it with
made-up clips. What it finds goes to /tmp/out/<name>.jsonl, one list a line: [program, figure, value]."""
import ctypes, json, os, select, shutil, signal, socket, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import calm, clips, wayland

RUN, SCREEN, HZ = "/tmp/run", "FIGURES", 165
SOCKET, DOOR, MARK = RUN + "/yobu/control.sock", "/tmp/door", "YOBU_FIGURES"
KEYS = [38, 50, 30, 25, 31, 46]  # l m a p s c
PICTURES = [(4, 3), (3, 9), (6, 11)]  # 32, 28 and 50: few clips have these numbers, and with the second one come pictures that the shelf has not shown yet
BACKSPACE = 14
GPU_ENV = dict(os.environ, WLR_RENDERER="gles2", WLR_RENDER_DRM_DEVICE=os.environ.get("GPU", ""))
libc = ctypes.CDLL(None)
LOG = open("/tmp/out/world.log", "a")
OUT = open(f"/tmp/out/{'-'.join(sys.argv[1:3])}.jsonl", "a")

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
retention_days = 3650
max_unpinned_items = %d
soft_budget_mib = 512
theme_source = "builtin"
[vision]
enabled = %s
"""
BUS = """<busconfig><type>session</type><listen>unix:path=/tmp/run/bus</listen><auth>EXTERNAL</auth><policy context="default">
<allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>"""


HOLDS = {"small": 1000, "big": 4258}  # clips in each history: with fewer everything would be faster
kept_back = None  # while a list, what is found goes there


def tell(program, figure, value):
    if kept_back is not None:
        kept_back.append((program, figure, value))
    else:
        print(json.dumps([program, figure, value]), file=OUT, flush=True)


def fault(what):
    """Something is wrong with the program: the run fails, whatever the figures say."""
    print(json.dumps(["", "fault", what]), file=OUT, flush=True)


def calmly(measure, *args, gpu=False):
    """Tells what `measure` finds, once other programs left it alone, and with every value how much they were in the way."""
    def act():
        global kept_back
        kept_back = []
        measure(*args)
        return kept_back
    global kept_back
    found, hindered = calm.calmly(act, gpu)
    kept_back = None
    for program, figure, value in found:
        tell(program, figure, value)
        tell(program, "hindered", [figure, hindered])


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
    size = f"{seen['width']}x{seen['height']} at {seen['refreshRate']:.0f} Hz"
    if size != f"5120x2160 at {HZ} Hz":
        sys.exit(f"the nested screen has {size}")
    tell("", "screen", size)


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
    tell("", "ready", True)
    return screen


def point(screen, x, y):
    hyprctl("dispatch", f"hl.dsp.cursor.move({{ x = {x}, y = {y} }})")
    screen.move(1, 0)
    screen.move(-1, 0)
    screen.sync()


def systemd():
    """Stands in for the systemd of the person: starts the shelf of the program that is being measured, with the channel that newer programs give it.
    While this script waits at the door, it gets that channel instead."""
    from gi.repository import Gio, GLib
    node = Gio.DBusNodeInfo.new_for_xml('<node><interface name="org.freedesktop.systemd1.Manager"><method name="StartUnit"><arg type="s" direction="in"/>'
                                        '<arg type="s" direction="in"/><arg type="o" direction="out"/></method><method name="StartTransientUnit"><arg type="s" direction="in"/>'
                                        '<arg type="s" direction="in"/><arg type="a(sv)" direction="in"/><arg type="a(sa(sv))" direction="in"/><arg type="o" direction="out"/></method></interface></node>')

    def call(bus, sender, path, name, method, args, answer):
        program, env = json.load(open("/tmp/shelf.json"))
        own = None
        if method == "StartTransientUnit":
            given = dict(args.unpack()[2])
            own = answer.get_message().get_unix_fd_list().get(given["StandardInputFileDescriptor"])
            open("/tmp/channel", "w").write(str(os.fstat(own).st_ino))
        if own and os.path.exists(DOOR):
            with socket.socket(socket.AF_UNIX) as s:
                s.connect(DOOR)
                socket.send_fds(s, [b"x"], [own])
        elif own and given["ExecStart"] == [(program, ["yobu-shelf"], False)] or args[0] == "yobu-ui.service":
            shelf = subprocess.Popen([program], env=env, stdin=own, stdout=LOG, stderr=LOG)
            threading.Thread(target=shelf.wait, daemon=True).start()
        else:
            fault(f"{args[0]} is asked for, which is not started here: what it costs is missing in the figures")
        if own:
            os.close(own)
        answer.return_value(GLib.Variant("(o)", ("/org/freedesktop/systemd1/job/1",)))

    Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.systemd1", 0, lambda bus, _: bus.register_object("/org/freedesktop/systemd1", node.interfaces[0], call), None, None)
    GLib.MainLoop().run()


def channel():
    """The shelf's own channel, for this script instead of a shelf."""
    with socket.socket(socket.AF_UNIX) as door:
        door.bind(DOOR)
        door.listen()
        door.settimeout(60)
        once("show")
        with door.accept()[0] as s:
            fd = socket.recv_fds(s, 1, 1)[1][0]
        os.remove(DOOR)
    return socket.socket(fileno=fd)


def has_channel(p, fds=range(200)):
    """Whether this process has the shelf's channel, over which permissions are given, at one of these numbers."""
    own, of = int(open("/tmp/channel").read()), os.pidfd_open(p)
    copies = [fd for fd in (libc.syscall(438, of, n, 0) for n in fds) if fd >= 0]  # pidfd_getfd
    found = any(os.fstat(fd).st_ino == own for fd in copies)
    for fd in copies + [of]:
        os.close(fd)
    return found


def handed_on(shelf):
    """What the shelf has started by now, and whether it has the channel too, which it never should. While it is being started it is still the shelf itself."""
    found = set()
    for p in alive():
        try:
            if int(open(f"/proc/{p}/stat").read().rsplit(")", 1)[1].split()[1]) == shelf and name_of(p) not in ["yobu-shelf", "?"]:
                found.add((name_of(p), has_channel(p)))
        except GONE:
            pass
    return found


# Yobu.
class Line:
    """A connection to the daemon. `shelf`: the one that is told when something changes."""

    def __init__(self, shelf=False):
        self.take(socket.socket(socket.AF_UNIX))
        self.s.connect(SOCKET)
        # Older programs believe whoever says that he is the shelf. The others have one channel for it.
        if shelf and not self.reply("attach", role="shelf")["ok"]:
            self.close()
            self.take(channel())
            self.ask("status")

    def take(self, s):
        self.s = s
        self.s.settimeout(60)
        self.f = s.makefile("rb")

    def raw(self, method, **params):
        self.s.sendall(json.dumps({"method": method, "params": params}).encode() + b"\n")
        return self.f.readline()

    def reply(self, method, **params):
        got = json.loads(self.raw(method, **params))
        while "event" in got:
            got = json.loads(self.f.readline())
        return got

    def ask(self, method, **params):
        got = self.reply(method, **params)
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
        self.data, self.kept = self.home + "/.local/share/yobu", f"/tmp/kept/{name}/{history}"
        self.kept = os.path.exists(self.kept) and self.kept
        if not self.kept and sys.argv[1] != "fill":
            sys.exit(f"{name} has no {history} history")
        if self.kept and (history == "small" or not os.path.exists(self.data)):
            shutil.rmtree(self.data, True)
            shutil.copytree(self.kept, self.data)
        os.makedirs(self.home + "/.config/yobu", exist_ok=True)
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
            status = json.loads(line.raw("status"))["data"]
        except (OSError, ValueError):
            return
        if status["memoryOnly"]:
            line.close()
        elif self.kept and status["items"] < HOLDS[self.history]:
            sys.exit(f"{self.name} has {status['items']} clips of {HOLDS[self.history]}")
        else:
            return line

    def toggle(self):
        os.posix_spawn(self.bin + "/yobu", ["yobu", "toggle"], self.env)

    def show_emoji(self):
        """Opens the shelf at Emoji, or as ever when the program has no such place."""
        there = os.path.exists(self.bin + "/plugins/emoji")
        os.posix_spawn(self.bin + "/yobu", ["yobu", "show", "emoji"] if there else ["yobu", "toggle"], self.env)

    def shelf(self):
        return next((p for p in alive() if name_of(p) == "yobu-shelf"), None)

    def end_shelf(self):
        p = self.shelf()
        if p:
            os.kill(p, signal.SIGTERM)
            until("the shelf ends", lambda: not self.shelf())

    def quiet(self):
        """Nothing waits for the lens and none is there, for longer than the daemon may wait until it starts one: two seconds after the one before."""
        since, end = time.monotonic(), time.monotonic() + 600
        while time.monotonic() - since < 2.3:
            read = self.line.ask("status")["vision"]
            if read["queued"] + read["running"] or any(name_of(p) == "yobu-lens" for p in alive()):
                since = time.monotonic()
            if since > end:
                sys.exit("the lens is never done")
            time.sleep(0.05)

    def stop(self, how=signal.SIGTERM):
        """Ends it. What it leaves running would count as part of the next one."""
        self.end_shelf()
        self.line.close()
        self.daemon.send_signal(how)
        self.daemon.wait(20)
        end = time.monotonic() + 3
        while (left := alive()) and time.monotonic() < end:
            time.sleep(0.02)
        if left and how == signal.SIGTERM:
            fault(f"{self.name} leaves running when it ends: {', '.join(map(name_of, left))}")
        for p in left:
            os.kill(p, signal.SIGKILL)
        until("nothing of it is left", lambda: not alive())


# What belongs to Yobu: programs from its folder or its plugins', what those started, what has the mark they were started with, and what has lost
# its parent: of the programs that this script starts only wl-copy does that.
def name_of(p):
    """yobu-shelf, or plugins/emoji/run, or bwrap for a program that is not Yobu's own."""
    try:
        where = os.readlink(f"/proc/{p}/exe")
    except OSError:
        return "?"
    return where.split("/", 3)[3] if where.startswith(("/tmp/new/", "/tmp/old/")) else os.path.basename(where)


GONE = FileNotFoundError, ProcessLookupError  # what a process that has ended answers. Any other error ends the run: it would count as nothing


def marked(p):
    try:
        return f"{MARK}=1".encode() in open(f"/proc/{p}/environ", "rb").read().split(b"\0")
    except PermissionError:
        return True  # it hides itself, as programs of Yobu do and none that this script starts


def alive():
    parent, own = {}, set()
    for p in map(int, filter(str.isdigit, os.listdir("/proc"))):
        try:
            state = open(f"/proc/{p}/stat").read().rsplit(")", 1)[1].split()
            if state[0] in "ZX":
                continue
            parent[p] = int(state[1])
            where = os.readlink(f"/proc/{p}/exe")
            alone = parent[p] == 1 and p != os.getpid() and where != "/usr/bin/wl-copy"
            if where.startswith(("/tmp/new/", "/tmp/old/", "/tmp/homes/")) or alone or marked(p):
                own.add(p)
        except GONE:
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
        except GONE:
            continue
        pss += of["Pss"]
        private += of["Anonymous"]
        parts[name_of(p)] = parts.get(name_of(p), 0) + of["Pss"]
    if "yobu" not in parts:
        sys.exit("there is no daemon to measure")
    return pss, private, parts


def cpu():
    """Processor time of Yobu so far, in ms, with that of the processes it started that have ended: process 1 has those it did not wait for."""
    of_children = lambda p: sum(map(int, open(f"/proc/{p}/stat").read().rsplit(")", 1)[1].split()[13:15])) * 1000 / os.sysconf("SC_CLK_TCK")
    return of_children(1) + sum(time.clock_gettime(~p << 3 | 2) * 1000 + of_children(p) for p in alive())


def wakes():
    """How often each thread of Yobu has gone to sleep and been woken."""
    got = {}
    for p in alive():
        for t in os.listdir(f"/proc/{p}/task"):
            try:
                got[p, t] = next(int(l.split()[1]) for l in open(f"/proc/{p}/task/{t}/status") if l.startswith("voluntary"))
            except GONE:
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
    line = Line(shelf=True)
    for mime, data in what:
        copy(screen, line, mime, data)
    if history == "big":
        for item in y.line.ask("query", query="", limit=100)["items"][::20]:
            y.line.ask("action", id=item["id"], action="favorite")
    line.close()
    y.quiet()
    got, want = y.line.ask("status"), len({d for _, d in what})
    if got["items"] != want or want != HOLDS[history]:
        sys.exit(f"{got['items']} of {want} clips were kept, {HOLDS[history]} are expected")
    tell(name, "filled " + history, [got["items"], got["bytes"]])
    y.stop()
    shutil.rmtree(f"/tmp/kept/{name}/{history}.part", True)
    shutil.copytree(y.data, f"/tmp/kept/{name}/{history}.part")
    os.rename(f"/tmp/kept/{name}/{history}.part", f"/tmp/kept/{name}/{history}")


# The figures about time.
def late(changes, end):
    """Pictures missed until `end`, which is a gap too when nothing changes any more before it."""
    return sum(max(round((min(b, end) - a) * HZ / 1000) - 1, 0) for a, b in zip(changes, changes[1:] + [end]) if a < end)


def look(y, screen, times, colds, only):
    """Opening, closing, searching and scrolling, as the pictures of the compositor show them. `only`: the figures that are needed, or "all"."""
    needed = lambda *names: only == "all" or any(x.startswith(names) for x in only.split(","))
    fingers, way = scroller(), -1

    def see(what, x, y_, w, h, ms, act, moves=None):
        """When something changed there: the first and the last time, and how many pictures were late. When nothing did, the time it had and all of them.
        `moves`: so long it has to move all the time. Without that a movement may slow down in its last third, until it rests."""
        changes = screen.watch(SCREEN, x, y_, w, h, ms, act)
        first, last = (changes[0], changes[-1]) if changes else (ms, ms)
        missed = late([0] + changes, moves or ms) if moves or not changes else late(changes, first + (last - first) * 0.7)
        for name, value in ("first", first), ("last", last), ("late", missed):
            tell(y.name, f"{what} {name}", value)
        return last

    def open_and_close():
        see("opening", 600, 1500, 4, 660, 480, y.toggle)
        see("closing", 600, 1500, 4, 660, 380, y.toggle)

    def search(key):
        # At the second card: the first one can be the same as before, and then nothing changes there.
        see("search", 1300, 1700, 4, 400, 480, lambda: screen.key(key, True))
        screen.key(key, False)
        screen.key(BACKSPACE)
        time.sleep(0.3)

    def fade(keys):
        # A daemon that has just started has no pictures to show yet, and they fade in.
        y.toggle()
        time.sleep(0.6)
        y.end_shelf()
        y.stop()
        y.start()
        y.toggle()
        time.sleep(1.5)
        one, two = keys
        screen.key(one, True)
        screen.key(one, False)
        time.sleep(0.6)
        # A line through all cards, wherever the pictures are.
        see("pictures", 100, 1900, 4900, 8, 480, lambda: screen.key(two, True))
        screen.key(two, False)
        screen.key(BACKSPACE)
        screen.key(BACKSPACE)
        time.sleep(0.3)

    def scroll():
        nonlocal way
        way = -way  # there and back, so that there is always something left to scroll
        see("scrolling", 600, 1900, 1300, 2, 1150, lambda: fingers(way), moves=970)
        time.sleep(0.3)

    def cold():
        y.end_shelf()
        time.sleep(0.3)
        see("cold", 600, 1500, 4, 660, 480, y.toggle)
        y.toggle()
        time.sleep(0.5)

    time.sleep(1.2)
    y.toggle()
    until("the shelf is there", y.shelf)
    time.sleep(1.2)
    y.toggle()
    time.sleep(0.6)
    for _ in range(times if needed("opening", "closing") else 0):
        calmly(open_and_close, gpu=True)
    y.toggle()
    time.sleep(0.8)
    for key in KEYS if needed("search") else []:
        calmly(search, key, gpu=True)
    for keys in PICTURES if needed("pictures") else []:
        calmly(fade, keys, gpu=True)
    point(screen, 3000 + 2500, 1900)
    time.sleep(0.4)
    for _ in range(4 if needed("scrolling") else 0):
        calmly(scroll, gpu=True)
    point(screen, 5000, 300)
    y.toggle()
    time.sleep(0.6)
    for _ in range(colds if needed("cold") else 0):
        calmly(cold, gpu=True)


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

    def timed(what, queries, least):
        once("query", query=queries[0], limit=100)
        for query in queries:
            t = time.perf_counter()
            got = once("query", query=query, limit=100)
            t = time.perf_counter() - t
            got = json.loads(got)
            if not got["ok"] or len(got["data"]["items"]) < least:
                sys.exit(f"{y.name} finds no {least} clips for the figure {what}: {got['error']}")
            tell(y.name, what, t * 1000)

    def copied(i):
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

    calmly(timed, "newest", [""] * 20, 100)
    calmly(timed, "letter", "lhtfkgsmwb", 1)
    for i in range(8):
        calmly(copied, i)


def paste(y, screen, what, pictures):
    """Two pictures of 5 MB put back on the clipboard in turn, until their last byte has arrived."""
    line, ids = Line(shelf=True), []
    for data in pictures:
        copy(screen, line, "image/png", data)
        ids.append(y.line.ask("query", query="", limit=1)["items"][0]["id"])
    line.close()
    time.sleep(0.6)
    into = [bytearray(1 << 20)]

    def back(i):
        end = time.monotonic() + 0.25
        while time.monotonic() < end:
            screen.read(20)
        line, was = Line(), screen.selection
        time.sleep(0.003)
        t = wayland.now()
        line.s.sendall(json.dumps({"method": "action", "params": {"id": ids[i % 2], "action": "copy"}}).encode() + b"\n")
        while screen.selection == was:
            screen.read(2000)
            if wayland.now() - t > 10000:
                sys.exit(f"{y.name} does not put a picture back")
        fd, size = screen.ask("image/png"), 0
        while select.select([fd], [], [], 10)[0] and (got := os.readv(fd, into)):
            size += got
        took = wayland.now() - t
        os.close(fd)
        if size != len(pictures[i % 2]):
            sys.exit(f"{size} bytes of {len(pictures[i % 2])} came back")
        tell(y.name, what, took)
        line.f.readline()
        line.close()

    for i in range(12):
        calmly(back, i)


def hundred(y, screen):
    """Processor time of all of Yobu for 100 copied texts, until nothing is left to do."""
    line, last = Line(shelf=True), " ".join(clips.WORDS)
    y.quiet()

    def copies():
        was, now = cpu(), time.time()
        for i in range(100):
            copy(screen, line, clips.TEXT, f"copy {now} {i}: {last[:i * 7 % 200]}".encode())
        y.quiet()
        tell(y.name, "processor", cpu() - was)

    calmly(copies)
    line.close()


def times(patience, rounds, openings, colds, only, *stages):
    """Every stage so many times with each program in turn, the short ones twice as often when there is more than one round."""
    screen, names = world(), os.environ["PROGRAMS"].split()
    pictures = [clips.noise(i, 2560, 700) for i in (5, 6)]
    calm.start(patience, GPU_ENV)
    time.sleep(1)
    do = {"look": lambda y, n: look(y, screen, int(openings), int(colds), only), "big": big, "paste": lambda y, _: paste(y, screen, "paste", pictures),
          "paste-unit": lambda y, _: paste(y, screen, "paste unit", pictures), "hundred": lambda y, _: hundred(y, screen)}
    for n in range(int(rounds) * 2 if int(rounds) > 1 else 1):
        for stage in stages if n < int(rounds) else [s for s in stages if s != "look"]:
            for name in names if n % 2 == 0 else names[::-1]:
                # The big history was measured as the units start Yobu, the others before the units had these settings.
                y = Yobu(name, "big" if stage == "big" else "small", vision=not stage.startswith("paste"), unit=stage not in ["look", "paste"])
                do[stage](y, n)
                y.stop()
    tell("", "quickest", calm.quickest())


# Memory and wake-ups.
def rest(name, how, starts, minute):
    """Memory at rest, with the shelf open, and a minute after it closed. Every start of the program is another chance. As for the README also with
    the shelf open at Emoji, in starts of its own after the others."""
    world()
    unit, count = how == "unit", int(starts)
    for i in range(-unit, count if unit else 2 * count):
        # When the README was written the shelf found no font caches and made them. An installed one has them: the first start is not counted.
        if not unit:
            shutil.rmtree(f"/tmp/homes/{name}/small/.cache", True)
        y, emoji = Yobu(name, "small", unit=unit), i >= count
        y.line.close()
        time.sleep(3)
        waiting = memory()
        y.show_emoji() if emoji else y.toggle()
        # What the shelf starts for its cards leaves again soon: it is looked at while it is there.
        end, started = time.monotonic() + 1.5, set()
        while time.monotonic() < end:
            if os.path.exists("/tmp/channel") and (shelf := y.shelf()):
                started |= handed_on(shelf)
            time.sleep(0.01)
        # The lens has just made the small pictures and leaves. If it stays, it counts.
        end = time.monotonic() + 3
        while time.monotonic() < end and any(name_of(p) == "yobu-lens" for p in alive()):
            time.sleep(0.05)
        opened = memory()
        if "yobu-shelf" not in opened[2]:
            sys.exit("the shelf does not come")
        if os.path.exists("/tmp/channel"):
            if not has_channel(y.shelf()) or has_channel(y.shelf(), [0]):
                fault("the shelf has its channel in the wrong place")
            if not started and not emoji:
                fault("the open shelf has started nothing")
            for whose in sorted(name for name, too in started if too):
                fault(f"the shelf's channel is open in {whose} too")
        y.toggle()
        if emoji:
            tell(name, "emoji open", opened)
        elif i >= 0:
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
            time.sleep(30)
            tell(name, how + " idle wakes", woken(was, time.monotonic() - began))
        else:
            time.sleep(0.5)
        y.line = Line()
        y.stop()


if __name__ == "__main__":
    what, *more = sys.argv[1:]
    {"systemd": systemd, "fill": fill, "times": times, "rest": rest}[what](*more)
