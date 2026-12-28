"""How the daemon starts the shelf: a stand-in for the systemd of the person. `t` is e2e.py with its helpers."""
import ctypes, os, queue, socket, stat, subprocess, sys, threading, time

NAME, PATH = "org.freedesktop.systemd1", "/org/freedesktop/systemd1"
NO_SHELF = "Yobu UI did not accept the command"
libc = ctypes.CDLL(None)
# The one on this sandbox's bus, from the first shelf on.
here = None


def dial(path):
    """An ordinary connection to the daemon, as every command has one."""
    s = socket.socket(socket.AF_UNIX)
    s.connect(path)
    return s


def channel(path):
    """The shelf's own channel: the end that the daemon hands to systemd for a shelf that is asked for. There is one at a time: whoever had
    the last one has to have hung up."""
    global here
    here = here or Systemd()
    here.forget()
    line = dial(path)
    line.sendall(b'{"method":"show"}\n')
    line.settimeout(8)
    if b'"ok":true' not in line.makefile("rb").readline():
        sys.exit("no shelf is started")
    return here.channel()


def greet(shelf):
    """What the shelf hears first on it, and says."""
    while shelf.line().get("event") != "show":
        pass
    shelf.events.remove("show")
    shelf.ask("status")


def serve(start, app=None, heard=lambda _name: None):
    """Has `start(name, mode, properties, descriptor)` called for every `StartTransientUnit` on this session's bus that comes with a
    descriptor. It answers whether that went well, and owns the descriptor. `app(name, mode, properties, types)` is called for one without:
    how its job ends, "" when nobody hears of that, False when it is refused, None when there is not even an answer. `heard` gets the names of
    all other calls. Answers what ends it, and a function that says of a unit how its job ended."""
    from gi.repository import Gio, GLib
    node = Gio.DBusNodeInfo.new_for_xml(f"""<node><interface name="{NAME}.Manager"><method name="StartTransientUnit"><arg type="s" direction="in"/><arg type="s" direction="in"/>
        <arg type="a(sv)" direction="in"/><arg type="a(sa(sv))" direction="in"/><arg type="o" direction="out"/></method><method name="Subscribe"/><method name="Unsubscribe"/></interface></node>""")
    bus = Gio.DBusConnection.new_for_address_sync(os.environ["DBUS_SESSION_BUS_ADDRESS"], Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
    up = threading.Event()

    def ended(name, how):
        bus.emit_signal(None, PATH, NAME + ".Manager", "JobRemoved", GLib.Variant("(uoss)", (1, PATH + "/job/1", name, how)))

    def answer(_bus, _sender, _path, _iface, method, what, call):
        if method != "StartTransientUnit":
            heard(method)
            return call.return_value(None)
        name, mode, properties, others = what.unpack()
        fds = call.get_message().get_unix_fd_list()
        properties = dict(properties, others=others)
        if not fds:
            given = what.get_child_value(2)
            types = [given.get_child_value(i) for i in range(given.n_children())]
            how = app(name, mode, properties, {t.get_child_value(0).get_string(): t.get_child_value(1).get_variant().get_type_string() for t in types})
            if how is False:
                call.return_dbus_error(NAME + ".NoSuchUnit", "made up")
            elif how is not None:
                call.return_value(GLib.Variant("(o)", (PATH + "/job/1",)))
                if how:
                    ended(name, how)
            return
        if start(name, mode, properties, fds.get(properties["StandardInputFileDescriptor"])):
            call.return_value(GLib.Variant("(o)", (PATH + "/job/1",)))
        else:
            call.return_dbus_error(NAME + ".NoSuchUnit", "made up")

    def loop():
        own = GLib.MainContext()
        own.push_thread_default()
        bus.register_object(PATH, node.interfaces[0], answer, None, None)
        bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName", GLib.Variant("(su)", (NAME, 0)), None, 0, -1)
        up.set()
        GLib.MainLoop.new(own, False).run()
    threading.Thread(target=loop, daemon=True).start()
    if not up.wait(5):
        sys.exit("the stand-in for systemd does not come")
    return lambda: bus.close_sync(None), ended


class Systemd:
    """Writes down what is asked for and keeps the channels. `well`: whether a start succeeds. `apps` has the starts of applications, and
    `job` how they end, as in `serve`; `at` is when the last one came and `types` those of its properties. `yobu-link` is really started:
    `links` has what was asked for, `linked` the processes."""

    def __init__(self):
        self.asked, self.ends, self.well = [], queue.Queue(), True
        self.apps, self.job, self.heard = [], "done", []
        self.links, self.linked = [], []
        self.leave, self.ended = serve(self.start, self.app, self.heard.append)

    def app(self, name, mode, properties, types):
        self.at, self.types = time.perf_counter(), types
        self.apps.append((name, mode, properties))
        return self.job

    def start(self, name, mode, properties, fd):
        if name.startswith("yobu-link-"):
            self.links.append((name, mode, properties))
            path, words, _ = properties["ExecStart"][0]
            self.linked.append(subprocess.Popen(words, executable=path, stdin=fd, env={"PATH": "/usr/bin"}))
            if "RuntimeMaxUSec" in properties:
                end = threading.Timer(properties["RuntimeMaxUSec"] / 1e6, self.linked[-1].terminate)
                end.daemon = True
                end.start()
            os.close(fd)
            return True
        self.asked.append((name, mode, properties))
        if self.well:
            self.ends.put(socket.socket(fileno=fd))
        else:
            os.close(fd)
        return self.well

    def channel(self):
        return self.ends.get(timeout=8)

    def forget(self):
        self.asked.clear()
        while not self.ends.empty():
            self.ends.get().close()


def sockets(pid):
    """Which ones a process has open, by their numbers. Only this script has the right to look."""
    found, of = set(), os.pidfd_open(pid)
    for n in range(200):
        fd = libc.syscall(438, of, n, 0)  # pidfd_getfd
        if fd >= 0:
            if stat.S_ISSOCK(os.fstat(fd).st_mode):
                found.add(os.fstat(fd).st_ino)
            os.close(fd)
    os.close(of)
    return found


def children(pid):
    found = []
    for p in filter(str.isdigit, os.listdir("/proc")):
        try:
            if int(open(f"/proc/{p}/stat").read().rsplit(")", 1)[1].split()[1]) == pid:
                found.append(int(p))
        except OSError:
            pass
    return found


# What a program that runs as the person tries at the daemon: to read which descriptors it has, and to take a copy of each.
TAKE = """
import ctypes, os, sys
pid, libc = int(sys.argv[1]), ctypes.CDLL(None, use_errno=True)
try:
    print(len(os.listdir(f"/proc/{pid}/fd")), "seen")
except PermissionError:
    pass
of = os.pidfd_open(pid)
print(sum(libc.syscall(438, of, fd, 0) >= 0 for fd in range(200)), "taken")
"""


def test(t):
    global here
    if here:
        here.leave()
        here = None
    daemon = t.start_daemon()
    late = "yobu: " + NO_SHELF
    t.ok("without systemd no shelf can be started", t.cli("show") == (1, "", late), t.cli("show"))
    t.ok("hiding one that is not there is fine", t.cli("hide")[0] == 0)
    here = systemd = Systemd()

    def heard(end, *what):
        """Whether the shelf hears this and nothing else first."""
        got = [t.json.loads(end.readline())["event"] for _ in what]
        return got == list(what)
    names = set()
    for name in ["show", "toggle", "settings"]:
        systemd.forget()
        t.ok(f"yobu {name} has a shelf started", t.cli(name)[0] == 0 and len(systemd.asked) == 1, systemd.asked)
        unit, mode, given = systemd.asked[0]
        names.add(unit)
        t.ok("with a unit of its own", unit.startswith(f"yobu-shelf-{daemon.pid}-") and unit.endswith(".service") and mode == "replace", systemd.asked)
        t.ok("that is gone when the shelf is, takes nothing along, and never lies on a disk", given == {
            "Description": "Yobu clipboard shelf", "CollectMode": "inactive-or-failed", "KillMode": "process", "MemorySwapMax": 0,
            "PartOf": ["graphical-session.target"], "After": ["graphical-session.target", "yobu.service"],
            "ExecStart": [(t.BIN + "/yobu-shelf", ["yobu-shelf"], False)], "StandardInputFileDescriptor": 0, "others": []}, given)
        shelf = t.Shelf(end=systemd.channel())
        t.ok("which hears what for", [shelf.line()["event"] for _ in "12"] == ["scheme", name], shelf.events)
        shelf.ask("status")
        shelf.events.clear()
        t.ok("one that is there is not started again", t.cli(name)[0] == 0 and len(systemd.asked) == 1, systemd.asked)
        shelf.event(name)
        t.ok("it alone may ask for what is the shelf's", "Yobu's own window" not in shelf.refused("plugin_look", name="nothing-there"))
        shelf.ask("status")
        shelf.close()
        # Until the daemon has heard of the hang-up it would tell that one, and start another.
        time.sleep(0.05)
    t.ok("no two of them had one name", len(names) == 3, names)

    # Nobody makes himself the shelf.
    systemd.forget()
    plain = t.Shelf(attach=False)
    for role in ["shelf", "own", ""]:
        t.ok("saying so makes nobody the shelf", plain.refused("attach", role=role) == "unsupported request")
    t.ok("he hears that it is not for him", plain.refused("plugin_look", name="x") == "Only Yobu's own window may do this.")
    t.cli("show")
    shelf = t.Shelf(end=systemd.channel())
    t.ok("nor does he hear what the shelf is told", shelf.line() and plain.ask("status") and plain.events == [], plain.events)
    shelf.ask("status")
    t.copy(t.written("A pier"), "image/png")
    lens = t.until("a helper of the daemon runs", lambda: [p for p in children(daemon.pid) if "yobu-lens" in open(f"/proc/{p}/cmdline").read()])
    mine = sockets(daemon.pid)
    t.ok("and has none of its channels", all(not sockets(p) & mine for p in lens) and len(mine) > 2, mine)
    t.until("the picture is looked at", lambda: t.vision_idle(shelf), 15)
    shelf.act(shelf.items(kind="image")[0]["id"], "delete")
    took = subprocess.run(["python3", "-I", "-c", TAKE, str(daemon.pid)], capture_output=True, text=True)
    t.ok("another program cannot look at them or copy them", took.stdout == "0 taken\n", took)
    by_hand = [subprocess.run([t.BIN + "/yobu-shelf"], capture_output=True, text=True, **how) for how in [{"stdin": subprocess.DEVNULL}, {"input": "x"}, {"preexec_fn": lambda: os.close(0)}]]
    t.ok("a shelf that somebody else starts says so and ends", all((r.returncode, r.stderr) == (1, "yobu-shelf: The shelf is started by yobu.\n") for r in by_hand), by_hand)
    shelf.close()
    time.sleep(0.05)

    # The last one was just leaving, and never heard of it.
    systemd.forget()
    t.cli("settings")
    systemd.channel().close()
    shelf = t.Shelf(end=systemd.channel())
    t.ok("another shelf is started for what the last one did not hear", [shelf.line()["event"] for _ in "12"] == ["scheme", "settings"] and len(systemd.asked) == 2, systemd.asked)
    shelf.close()
    t.EXPECTED.append(("yobu: the shelf ended without a word", 1))
    t.until("but only once", lambda: "ended without a word" in open("/tmp/daemon.log").read())
    time.sleep(0.05)
    t.ok("so nothing starts for ever", len(systemd.asked) == 2, systemd.asked)

    systemd.forget()
    systemd.well = False
    t.ok("a start that fails is told", t.cli("show") == (1, "", late))
    systemd.well = True
    t.cli("show")
    shelf = t.Shelf(end=systemd.channel())
    t.ok("and nothing opens by itself later", [shelf.line()["event"] for _ in "12"] == ["scheme", "show"] and shelf.ask("status") and shelf.events == ["scheme", "show"], shelf.events)
    t.stop(daemon)
    t.ok("the shelf hears that the daemon is gone", shelf.f.readline() == b"")


def start_programs(program):
    """`systemd.py PROGRAM`: starts it whenever a shelf is asked for, with this output and environment, for a look at the real one in a
    compositor of its own. One line for each: its number."""
    def start(_name, _mode, _properties, fd):
        shelf = subprocess.Popen([program], stdin=fd)
        os.close(fd)
        print(shelf.pid, flush=True)
        threading.Thread(target=shelf.wait, daemon=True).start()
        return True
    serve(start)
    threading.Event().wait()


if __name__ == "__main__":
    start_programs(sys.argv[1])
