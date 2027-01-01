"""What scripts/e2e.sh runs inside its sandbox. Everything here is made up."""
import base64, ctypes, http.server, json, os, re, signal, socket, ssl, statistics, subprocess, sys, threading, time
# The parts in files of their own: each has `test(t)`, where `t` is this file. Without the name of the folder Python does not look here.
sys.path.insert(0, "/tmp/e2e")
import allow, apps, everything, hide, made, smooth, sources, systemd, threads, update

BIN, HOME, RUN = "/tmp/bin", "/tmp/home", "/tmp/run"
YOBU, DB = BIN + "/yobu", HOME + "/.local/share/yobu/yobu.db"
CONFIG = HOME + "/.config/yobu/config.toml"
THEMES, SCHEME = HOME + "/.config/yobu/themes", HOME + "/.local/state/caelestia/scheme.json"
TEXT = "text/plain;charset=utf-8"
OURS, KEEP_OUT = "application/x-yobu-clip", "x-kde-passwordManagerHint"
libc = ctypes.CDLL(None)
began, checks = time.monotonic(), 0
# What the daemon may say in its log besides, each line with how often: a part that makes it say something adds it here.
EXPECTED = []


def ok(what, good, seen=""):
    global checks
    checks += 1
    if not good:
        fail(what, seen)


def fail(what, seen=""):
    print(f"FAILED after {time.monotonic() - began:.1f} s: {what}\n{seen}\n--- daemon log\n{open('/tmp/daemon.log').read()}", file=sys.stderr)
    sys.exit(1)


def until(what, test, seconds=8.0):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        got = test()
        if got:
            ok(what, True)
            return got
        time.sleep(0.01)
    ok(what, False, "still not so after %.0f s" % seconds)


def cli(*args, **more):
    r = subprocess.run([YOBU, *args], capture_output=True, text=True, **more)
    return r.returncode, r.stdout.rstrip("\n"), r.stderr.rstrip("\n")


def copy(data, mime=None, *more):
    subprocess.run(["wl-copy", *(["--type", mime] if mime else []), *more], input=data if isinstance(data, bytes) else data.encode(), check=True)


def pasted(mime=None):
    return subprocess.run(["wl-paste", "-n", *(["--type", mime] if mime else [])], capture_output=True).stdout


def offered():
    return subprocess.run(["wl-paste", "--list-types"], capture_output=True, text=True).stdout.split("\n")


class Shelf:
    """The shelf's side of its channel, or with `attach=False` that of anybody on the control socket. There is one shelf at a time."""

    def __init__(self, attach=True, end=None):
        self.seen = set()
        if attach and not end:
            self.open()
        else:
            self.take(end or systemd.dial(RUN + "/yobu/control.sock"))

    def take(self, end):
        end.settimeout(8)
        # `wants` is what the desktop wanted, each time it was said: dark, not dark, or None for neither.
        self.s, self.f, self.events, self.wants = end, end.makefile("rb"), [], []

    def open(self):
        """Another shelf in the place of this one."""
        if hasattr(self, "s"):
            self.close()
        self.take(systemd.channel(RUN + "/yobu/control.sock"))
        systemd.greet(self)

    def close(self):
        self.f.close()
        self.s.close()

    def line(self):
        got = json.loads(self.f.readline())
        if "event" in got:
            self.events.append(got["event"])
            if got["event"] == "scheme":
                self.wants.append(got.get("dark"))
        return got

    def reply(self, method, **params):
        self.s.sendall(json.dumps({"method": method, "params": params}).encode() + b"\n")
        while "ok" not in (got := self.line()):
            pass
        return got

    def ask(self, method, **params):
        got = self.reply(method, **params)
        if not got["ok"]:
            fail(f"the daemon does {method}", got["error"])
        return got["data"]

    def refused(self, method, **params):
        got = self.reply(method, **params)
        ok(f"the daemon refuses {method}", not got["ok"])
        return got["error"]

    def act(self, id, action, **more):
        return self.ask("action", id=str(id), action=action, **more)

    def event(self, name):
        while name not in self.events:
            self.line()
        self.events.clear()

    def items(self, query="", **more):
        return self.ask("query", query=query, **more)["items"]

    def with_word(self, word):
        """Every clip with it, covered ones too: a search leaves those out."""
        return [i for i in self.items(limit=1000) if word in i["title"] + i["preview"]]

    def bytes(self, id):
        head = self.ask("payload", id=str(id))
        return head, self.f.read(head["size"])

    def newest(self, test, what, **more):
        """The newest item, once it is not one of those seen before and `test` holds for it."""
        item = until(what, lambda: next((i for i in self.items(limit=1, **more) if i["id"] not in self.seen and test(i)), None))
        self.seen.add(item["id"])
        return item


def written(text):
    """A picture with `text` in it."""
    subprocess.run(["pango-view", "--no-display", "--font=Sans 28", "--margin=30", "--text=" + text, "--output=/tmp/text.png"], check=True, stderr=subprocess.DEVNULL)
    # Some programs leave a few bytes behind the end of a picture.
    return open("/tmp/text.png", "rb").read() + b"\n"


def start_daemon(**more):
    def like_the_unit():
        libc.prctl(41, 1, 0, 0, 0)  # MemoryTHP=disable
        # systemd does not do this, but a program that starts the daemon by hand may.
        signal.signal(signal.SIGCHLD, signal.SIG_IGN)
    # The applications of this computer are nobody's business here.
    env = {**os.environ, "MALLOC_TRIM_THRESHOLD_": "131072", "BLOOD_THREADS": "2", "HYPRLAND_INSTANCE_SIGNATURE": "made-up", "XDG_DATA_DIRS": "/tmp/nothing", **more}
    p = subprocess.Popen([YOBU, "daemon"], stderr=open("/tmp/daemon.log", "a"), env=env, preexec_fn=like_the_unit)
    until("the daemon answers", lambda: cli("status")[0] == 0)
    ignored = int(open(f"/proc/{p.pid}/status").read().split("SigIgn:")[1].split()[0], 16)
    ok("the daemon collects its programs itself, or their numbers would go to others", not ignored >> signal.SIGCHLD - 1 & 1, hex(ignored))
    return p


def stop(p):
    p.terminate()
    ok("the daemon stops cleanly", p.wait(5) == 0 and not os.path.exists(RUN + "/yobu/control.sock"))


def background(args, ready, what, **more):
    log = open("/tmp/helpers.log", "a")
    p = subprocess.Popen(args, stdout=log, stderr=log, **more)
    until(what, ready)
    return p


def keyring(action, **more):
    """`secret-tool` on the item that holds the database key."""
    return subprocess.run(["secret-tool", action, "service", "dev.yobu.database", "username", "sqlcipher"], capture_output=True, **more).stdout


def world():
    """The bus and the compositor of this sandbox. The bus starts nothing by itself; that it should start a portal leaves a file."""
    os.makedirs(HOME + "/.config/yobu")
    os.makedirs("/tmp/services")
    open("/tmp/services/portal.service", "w").write("[D-BUS Service]\nName=org.freedesktop.portal.Desktop\nExec=/usr/bin/touch /tmp/portal-wanted\n")
    open("/tmp/bus.conf", "w").write(f"""<busconfig><type>session</type><listen>unix:path={RUN}/bus</listen><auth>EXTERNAL</auth><servicedir>/tmp/services</servicedir>
        <policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>""")
    background(["dbus-daemon", "--config-file=/tmp/bus.conf", "--nofork", "--nopidfile"], lambda: os.path.exists(RUN + "/bus"), "the bus is up")
    # The key that is V in the first layout has another letter in the second.
    keys = dict(os.environ, XKB_DEFAULT_LAYOUT="us,us", XKB_DEFAULT_VARIANT="dvorak,")
    background(["/tmp/work/compositor", "w0"], lambda: os.path.exists(RUN + "/w0"), "the compositor is up", env=keys)


def start_keyring():
    r, w = os.pipe()
    os.write(w, b"made-up password")
    os.close(w)
    subprocess.Popen(["gnome-keyring-daemon", "--unlock", "--foreground", "--components=secrets"], stdin=r, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    until("the history moves to the disk", lambda: not json.loads(cli("status")[1])["memoryOnly"])


def page():
    """A web page at a public address, on this sandbox's own network, and what stands for X and FxTwitter. Answers the command
    lines that tell which page, and the hosts asked."""
    picture, told, hosts = written("hi"), [], []

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            for p in filter(str.isdigit, os.listdir("/proc")):
                try:
                    line = open(f"/proc/{p}/cmdline").read()
                except OSError:
                    continue
                if "page.test/" in line:
                    told.append(line)
            host = self.headers["Host"]
            hosts.append(host)
            if host == "publish.x.com":
                # The words of a made-up post, with a picture in it when its number is even.
                shown = "<a href='https://t.co/a'>pic.twitter.com/a</a>" if int(self.path.split("%2F")[-1]) % 2 == 0 else ""
                body, kind = json.dumps({"author_name": "Some One", "html": f"<blockquote><p>Made up {shown}</p></blockquote>"}).encode(), "application/json"
            elif host == "api.fxtwitter.com":
                if self.path.endswith("/40"):
                    time.sleep(1)
                body, kind = json.dumps({"code": 200, "status": {"media": {"all": [{"type": "photo", "url": "https://pbs.twimg.com/p.png?name=orig"}]}}}).encode(), "application/json"
            else:
                body, kind = (picture, "image/png") if self.path.startswith("/p.png") else (b"<title>x</title><meta property='og:title' content=\"Made up, isn't it\"><meta property='og:image' content='/p.png'>", "text/html")
            self.send_response(200)
            self.send_header("Content-Type", kind)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *_):
            pass

    server = http.server.ThreadingHTTPServer(("93.184.216.34", 443), Handler)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain("/tmp/work/cert.pem", "/tmp/work/key.pem")
    server.socket = context.wrap_socket(server.socket, server_side=True)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    page.server = server
    return told, hosts


def settle(shelf, change):
    """Changes the settings with `change`, as the settings window does."""
    now = shelf.ask("settings_get")
    change(now["config"])
    shelf.ask("settings_update", config=now["config"], base_revision=now["revision"])


def vision_idle(shelf):
    v = shelf.ask("vision_command", action="status")
    return v if v["queued"] + v["running"] == 0 else None


def lens_state():
    """What the kernel says about the lens that the daemon started: R, S, or T while it is stopped."""
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            if open(f"/proc/{pid}/cmdline").read().endswith("yobu-lens\0work\0"):
                return open(f"/proc/{pid}/stat").read().rsplit(")", 1)[1].split()[0]
        except OSError:
            pass


def hostile(daemon, shelf):
    """What another program of the session can do. Each of these once ended, blinded or blocked the daemon."""
    copy("http://\u00e9")
    odd = shelf.newest(lambda i: i["kind"] == "url", "a copied link to nowhere is one")
    shelf.refused("url_source", id=odd["id"])
    ask = ["dbus-send", "--session", "--print-reply", f"--dest=org.kde.StatusNotifierItem-{daemon.pid}-1", "/StatusNotifierItem", "org.freedesktop.DBus.Properties.Get"]
    ok("a senseless call to the tray is refused", subprocess.run(ask, capture_output=True).returncode != 0)
    ok("and the next one answered", b"yobu" in subprocess.run(ask + ["string:org.kde.StatusNotifierItem", "string:Id"], capture_output=True).stdout.lower())
    idle = [Shelf(False) for _ in range(80)]
    ok("forgotten connections keep nobody out", cli("status")[0] == 0 and shelf.items(limit=1)[0]["id"] == odd["id"], len(idle))

    # An excluded application in front, first as Hyprland says, then while Hyprland says nothing.
    pictures = len(shelf.items(kind="image"))
    os.makedirs(RUN + "/hypr/made-up")
    hypr = socket.socket(socket.AF_UNIX)
    hypr.bind(RUN + "/hypr/made-up/.socket.sock")
    hypr.listen()
    hypr.settimeout(8)

    def copied_in_front_of(windows, *what):
        """Copies while Hyprland has these windows, the one in front first."""
        there = [{"address": f"0x{n + 1}", "class": c, "title": "caf\xe9", "workspace": {"id": 1, "name": "1"}, "focusHistoryID": n} for n, c in enumerate(windows)]
        copying = threading.Thread(target=copy, args=what)
        copying.start()
        for answer in [there[0], there[::-1]][:1 + (windows[0] == "swappy")]:
            asked = hypr.accept()[0]
            asked.recv(100)
            # A title comes as the window set it, here not in UTF-8.
            asked.sendall(json.dumps(answer, ensure_ascii=False).encode("latin-1"))
            asked.close()
        copying.join()
    copied_in_front_of(["1password"], "vault one")
    copied_in_front_of(["com.onepassword.OnePassword"], "vault by its new name")
    copied_in_front_of(["swappy", "com.onepassword.OnePassword", "some.app"], written("vault in a picture"), "image/png")
    copied_in_front_of(["swappy", "some.app", "com.onepassword.OnePassword"], written("vault beside the application"), "image/png")
    copied_in_front_of(["swappy", "some.app"], written("A harbour"), "image/png")
    shot = shelf.newest(lambda i: i["title"] == "Screenshot", "a screenshot is called one, whatever tool copied it")
    ok("and comes from the application below the tool", shot["source"]["name"] == "Some App" and shot["source"]["id"] == "some.app", shot["source"])
    ok("none of an excluded application is kept", len(shelf.items(kind="image")) == pictures + 1)
    copy("vault two")
    unanswered = hypr.accept()[0]
    unanswered.recv(100)
    hypr.close()
    copy("after the safe")
    last = shelf.newest(lambda i: i["title"] == "after the safe", "copies are captured again")
    ok("nothing is kept that may come from an excluded application", not shelf.with_word("vault"), shelf.with_word("vault"))
    for i in (odd, shot, last):
        shelf.act(i["id"], "delete")


def shortcut(shelf):
    """Other keys call the shelf. Hyprland is asked for them and may refuse, and the settings say what is so."""
    path = RUN + "/hypr/made-up/.socket.sock"
    if os.path.exists(path):
        os.unlink(path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    line = lambda held, key, name: {"modmask": held, "submap": "", "key": key, "keycode": 0, "description": name, "dispatcher": "HL.Dispatcher(global)", "arg": "6"}
    there = [line(65, "V", "Yobu"), line(64, "B", "Browser")]
    told, stubborn = [], []
    # What the lines in Hyprland's file keep of theirs.
    bound = [there[0]]
    accepted = HOME + "/.local/state/yobu/shortcut"
    late = []
    hypr = socket.socket(socket.AF_UNIX)
    hypr.bind(path)
    hypr.listen()
    held = {"Shift": 1, "Ctrl": 4, "Alt": 8, "Super": 64}

    def answers():
        while True:
            try:
                asked = hypr.accept()[0]
            except OSError:
                return
            said = asked.recv(4096).decode()
            if said == "j/binds":
                asked.sendall(json.dumps(there).encode())
            elif said.startswith("eval "):
                told.append(said)
                put = re.fullmatch(r'eval local new = hl\.bind\("([^"]+)", hl\.dsp\.global\("yobu:toggle"\), \{ description = "(Yobu)" \}\) if not new then error\("not bound"\) end if yobu_bound then yobu_bound:remove\(\)(?: else hl\.unbind\("[^"]+"\))? end yobu_bound = new', said)
                if put and stubborn != ["no"]:
                    *mods, key = put[1].split(" + ")
                    new = line(sum(held[m] for m in mods), key, put[2])
                    there[:] = [b for b in there if b is not bound[0]] + [new]
                    bound[0] = new
                # Late, it does what it was asked for and nobody hears of it.
                if stubborn == ["late"]:
                    stubborn.clear()
                    late.append(asked)
                    continue
                asked.sendall(b"ok" if put and not stubborn else b"error: no")
            else:
                asked.sendall(b"{}")
            asked.close()
    threading.Thread(target=answers, daemon=True).start()

    def choose(keys, ask=None):
        now = shelf.ask("settings_get")
        now["config"]["shortcut"] = keys
        return (ask or shelf.ask)("settings_update", config=now["config"], base_revision=now["revision"])
    ours = lambda: [(b["modmask"], b["key"]) for b in there if b["description"] == "Yobu"]
    ok("the settings say which keys open Yobu", shelf.ask("settings_get")["keys"] == "Super+Shift+V")
    ok("others are taken", choose("Ctrl+Alt+PageUp")["keys"] == "Ctrl+Alt+PageUp" and ours() == [(12, "Page_Up")], (told, there))
    ok("and stand in the file", 'shortcut = "Ctrl+Alt+PageUp"' in open(CONFIG).read())
    ok("and in the one that Hyprland reads", open(accepted).read() == "Ctrl + Alt + Page_Up\n", open(accepted).read())
    ok("a sign goes by its name", choose("Super+`")["keys"] == "Super+`" and ours() == [(64, "grave")] and open(accepted).read() == "Super + grave\n", there)
    choose("Ctrl+Alt+PageUp")
    why = choose("Super+B", shelf.refused)
    ok("those of something else are not", why == "Super+B is taken by something else in Hyprland. Choose other keys." and ours() == [(12, "Page_Up")], why)
    n = len(told)
    for bad in ['V', 'Ctrl+V', 'Super+") os.execute("x', 'Super+Shift', 'Ctrl+Shift+V']:
        choose(bad, shelf.refused)
    ok("what is none, or programs need, never gets to Hyprland", len(told) == n, told[n:])
    stubborn.append("no")
    ok("nor are any that Hyprland does not take", choose("Super+F5", shelf.refused).startswith("Hyprland did not take Super+F5"))
    stubborn[:] = ["late"]
    ok("a late answer counts as none, and what came of it is undone", choose("Super+F5", shelf.refused).startswith("Hyprland did not take") and ours() == [(12, "Page_Up")], ours())
    # Somebody has the same keys in a mode of Hyprland, and beside Yobu's.
    others = [dict(line(12, "Page_Up", "Mine"), submap="resize"), line(8, "F9", "Mine")]
    there.extend(others)
    now = shelf.ask("settings_get")
    ok("the old ones stay after all of that", now["config"]["shortcut"] == now["keys"] == "Ctrl+Alt+PageUp" and ours() == [(12, "Page_Up")], now["keys"])
    now["config"]["shortcut"] = "Super+F6"
    shelf.refused("settings_update", config=now["config"], base_revision="0" * 64)
    ok("also when only the file cannot be written", ours() == [(12, "Page_Up")], there)
    edit = open(CONFIG).read().replace('"Ctrl+Alt+PageUp"', '"super + f7"')

    def written(text):
        # At once: an empty file in between would ask for the usual keys.
        with open(CONFIG + ".new", "w") as f:
            f.write(text)
        os.replace(CONFIG + ".new", CONFIG)
    written(edit)
    until("keys that are written into the file work as well", lambda: ours() == [(64, "F7")])
    written(edit.replace('"super + f7"', '"Alt+F9"'))
    EXPECTED.append(("yobu: warning: Alt+F9 is taken by something else in Hyprland. Choose other keys.", 1))
    time.sleep(1)
    ok("but none that somebody has, and Hyprland will not hear of them", ours() == [(64, "F7")] and open(accepted).read() == "Super + F7\n", (there, open(accepted).read()))
    ok("the usual ones come back", choose("")["keys"] == "Super+Shift+V" and ours() == [(65, "V")] and "shortcut" not in open(CONFIG).read() and not os.path.exists(accepted), there)
    ok("and the others were left alone", [b for b in there if b["description"] != "Yobu"] == [line(64, "B", "Browser")] + others, there)
    hypr.close()
    os.unlink(path)


def marked(shelf, note, secret):
    """Copies that a password manager marks: nobody asks for a byte of them, nothing keeps them, nothing takes their place."""
    def copied(data, *how):
        """Copies with a program that stays and writes down what it hears."""
        p = subprocess.Popen(["wl-copy", "--foreground", *how], stdin=subprocess.PIPE, stderr=open("/tmp/asked", "w"), env=dict(os.environ, WAYLAND_DEBUG="1"))
        p.stdin.write(data)
        p.stdin.close()
        until("it is on the clipboard", lambda: "text/plain" in offered() if not how else KEEP_OUT in offered())
        time.sleep(0.15)
        return p
    asked = lambda: [l.split(".send(")[1] for l in open("/tmp/asked") if ".send(" in l]
    plain = copied(b"an open word")
    shelf.newest(lambda i: i["title"] == "an open word", "a copy without a mark is read")
    ok("which its program notices", len(asked()) == 1, asked())
    plain.terminate()
    before = shelf.items()
    for data, *kind in [(b"vault marked",), (written("vault in a marked picture"), "--type", "image/png"), (b"file:///tmp/files/a.png\r\n", "--type", "text/uri-list")]:
        manager = copied(data, "--sensitive", *kind)
        # Not even what the mark says, so it counts whatever that is.
        ok("of a marked copy nothing is asked for", asked() == [], asked())
        ok("nor is it kept", shelf.items() == before, shelf.items(limit=1))
        manager.terminate()
        manager.wait()
        time.sleep(0.15)
        ok("when its program goes the clipboard stays empty", pasted() == b"" and OURS not in offered(), offered())
    shelf.act(note["id"], "copy")
    copy("vault over a clip of Yobu's", None, "--sensitive")
    ok("a marked copy takes the clipboard from Yobu", pasted() == b"vault over a clip of Yobu's")
    copy("", None, "--clear")
    time.sleep(0.15)
    ok("which does not take it back when that is emptied", pasted() == b"" and OURS not in offered(), offered())
    first = shelf.items(limit=1)[0]
    # Bitwarden empties the clipboard with a text of no length, and not always a marked one.
    copy("", "text/plain")
    copy("vault before a card is chosen", None, "--sensitive")
    time.sleep(0.15)
    ok("the first card stays the one it was", shelf.items(limit=1)[0] == first, first)
    shelf.act(first["id"], "copy")
    ok("and puts itself on the clipboard, not what was marked", pasted() == first["title"].encode(), pasted())
    for i in range(25):
        copy(f"vault, quick {i}", None, "--sensitive")
        copy(f"open, quick {i}")
    shelf.newest(lambda i: i["title"] == "open, quick 24", "what is copied right after a marked copy is kept")
    for i in range(25):
        copy(f"open, quicker {i}")
        copy(f"vault, quicker {i}", None, "--sensitive")
    time.sleep(0.15)
    ok("no marked copy slips in with the others", not shelf.with_word("vault"), shelf.with_word("vault"))

    # Yobu marks a covered clip the same way, with a mark of its own beside it.
    before = {i["id"]: i for i in shelf.items(limit=1000)}
    shelf.act(secret["id"], "copy")
    types = offered()
    ok("a covered clip goes back to the clipboard", pasted() == b"password: hunter2hunter2" and OURS in types and KEEP_OUT in types, types)
    time.sleep(0.15)
    after = {i["id"]: i for i in shelf.items(limit=1000)}
    ok("and stays in the history, covered", after.keys() == before.keys() and after[secret["id"]]["sensitive"], after.get(secret["id"]))
    for i in shelf.items("quick", limit=1000) + shelf.items("an open word"):
        shelf.act(i["id"], "delete")


def pasting(shelf, note, image, secret):
    """Which keys Hyprland is asked to press, by the window the shelf was opened from and by what is pasted."""
    os.remove(RUN + "/hypr/made-up/.socket.sock")
    hypr = socket.socket(socket.AF_UNIX)
    hypr.bind(RUN + "/hypr/made-up/.socket.sock")
    hypr.listen()
    front, pressed, focused, windows, steps = [""], [], [0.0], [], []

    def answer():
        while True:
            try:
                asked = hypr.accept()[0]
            except OSError:
                return
            what, said = asked.recv(4096).decode(), "[]"
            if what == "j/activewindow":
                said = json.dumps({"address": "0xa1", "class": front[0], "title": "made up"})
            if what == "j/clients":
                said = json.dumps(windows)
            if "dispatch" in what:
                said = "ok"
                steps.append([x.split("dsp.")[1] for x in what.split(";")])
            if "dsp.focus" in what:
                focused[0] = time.monotonic()
            if "send_shortcut" in what:
                pressed.append((what.split('"')[1], what.split('"')[3], "address:0xa1" in what))
            asked.sendall(said.encode())
            asked.close()
    threading.Thread(target=answer, daemon=True).start()

    def into(window, item):
        front[0] = window
        pressed.clear()
        cli("show")
        shelf.act(item["id"], "paste")
        return pressed[0] if len(pressed) == 1 else pressed
    ok("text goes into a terminal with its own keys", into("footclient", note) == ("CTRL SHIFT", "code:60", True), pressed)
    ok("a picture with those that the program in it takes", into("footclient", image) == ("CTRL", "code:60", True), pressed)
    ok("everything else gets Ctrl and the key that is V in the first layout", into("some.app", note) == ("CTRL", "code:60", True), pressed)
    ok("nothing is pressed where no key pastes", into("XTerm", note) == [], pressed)

    ok("a covered clip is pasted like any other", into("some.app", secret) == ("CTRL", "code:60", True), pressed)

    # Hyprland puts the pointer into the middle of the window with the keyboard, and the keyboard goes to what lies under the pointer when
    # the shelf lets go of it. That may be at any time, so the window gets it again in the same request that moves the pointer away.
    emoji = next(x for x in shelf.ask("sources")["sources"] if x["name"] == "yobu/app.yobu.emoji")
    for floating in (True, False):
        windows[:] = [{"address": a, "at": at, "size": size, "workspace": {"id": 1, "name": "1"}, "floating": f} for a, at, size, f in
                      [("0xa1", [0, 0], [1900, 1000], False), ("0xb2", [480, 160], [900, 680], floating)]]
        for what, paste in [("a clip", lambda: shelf.act(note["id"], "paste")), ("an entry", lambda: shelf.ask("entry", plugin=emoji["plugin"], turn=emoji["turn"], value="\U0001f34e", action="paste"))]:
            cli("show")
            steps.clear()
            paste()
            focus = 'focus({ window = "address:0xa1" })'
            ok(f"{what}: the window gets the keyboard and the pointer goes where nothing lies over it, at once" if floating else f"{what}: it stays when nothing does",
               steps[:-1] == [[focus, "window.bring_to_top()", focus]] + [[focus, "cursor.move({ x = 1425, y = 500 })"]] * floating and steps[-1][0].startswith("send_shortcut"), steps)
    windows.clear()

    def meanwhile(text, *how, item=note):
        """The answer to a paste, when another program copies `text` or clears the clipboard between Yobu's copy and its keys."""
        for _ in range(20):
            copy("somewhere to start from")
            front[0], got = "some.app", []
            pressed.clear()
            cli("show")
            paste = threading.Thread(target=lambda: got.append(shelf.reply("action", id=item["id"], action="paste")))
            paste.start()
            while OURS not in offered():
                pass
            copy(text, None, *(how if text else ["--clear"]))
            late = time.monotonic() - focused[0] > 0.025
            paste.join()
            if not late:
                return got[0]
        fail("the other program copies in time")
    got = meanwhile("copied by another program")
    ok("nothing is pressed when another program took the clipboard", pressed == [], pressed)
    ok("and the shelf hears why", not got["ok"] and got["error"] == "Another program took the clipboard, so nothing was pasted", got)
    ok("which keeps what it copied", pasted() == b"copied by another program")
    ok("nor when it is empty", not meanwhile("")["ok"] and pressed == [], pressed)
    ok("one that only keeps the clipboard alive is no other", meanwhile("needle in a haystack")["ok"] and len(pressed) == 1, pressed)
    ok("nor is one that keeps a covered clip alive with both marks", meanwhile("password: hunter2hunter2", "--sensitive", "--type", OURS, item=secret)["ok"] and len(pressed) == 1, pressed)
    ok("with the password manager's mark alone nobody can tell what it is", not meanwhile("password: hunter2hunter2", "--sensitive", item=secret)["ok"] and pressed == [], pressed)
    # A listening socket that is only closed keeps its last accept waiting.
    hypr.shutdown(socket.SHUT_RDWR)
    hypr.close()


def themes(shelf, note):
    """A copied theme, the user's own ones, and the commands for both."""
    look = {"yobu": 1, "name": "Seaglass", "dark": {"canvas": "#0a1420", "accent": "#5bd0d6"}}
    text = json.dumps(look)
    copy(text)
    sea = shelf.newest(lambda i: "theme" in i["metadata"], "a copied theme is recognised", kind="code")
    card = sea["metadata"]["theme"]
    ok("by its name and its colors", sorted(card) == ["dark", "name"] and card["name"] == "Seaglass" and card["dark"]["canvas"] == "#0a1420" and card["dark"]["accent"] == "#5bd0d6", card)
    ok("and is JSON like any other", [(i["title"], i["metadata"]["language"]) for i in shelf.items("seaglass", kind="code")] == [("JSON code", "json")], sea)
    shelf.act(sea["id"], "copy")
    ok("that is pasted as it was copied", pasted() == text.encode() == shelf.bytes(sea["id"])[1])
    copy("/* mine */ " + text)
    noted = shelf.newest(lambda i: True, "also with a comment on its only line", kind="code")
    ok("which hides that it is JSON", noted["title"] == "JSON code" and noted["metadata"]["theme"] == card, noted)
    shelf.act(noted["id"], "delete")
    ok("nothing else is one", [i["id"] for i in shelf.items() if "theme" in i["metadata"]] == [sea["id"]])

    def add(how="", **what):
        got = shelf.ask("theme_add", action=how, **what)
        ok("the name is the theme's", got.pop("name").startswith("Seaglass"), got)
        return got
    file = THEMES + "/seaglass.json"
    ok("it is added to the user's own", add(id=sea["id"]) == {"id": "seaglass", "result": "added"} and json.load(open(file)) == look)
    ok("in a private file", os.stat(file).st_mode & 0o777 == 0o600 and os.stat(THEMES).st_mode & 0o777 == 0o700 and os.listdir(THEMES) == ["seaglass.json"])
    other = json.dumps(dict(look, dark={"canvas": "#200a14", "accent": "#5bd0d6"}))
    ok("once", add(id=sea["id"]) == add(value=text) == {"id": "seaglass", "result": "same"})
    ok("another one with its name replaces nothing unasked", add(value=other) == {"id": "seaglass", "result": "taken"} and json.load(open(file)) == look and len(os.listdir(THEMES)) == 1)
    ok("but goes beside it", add("both", value=other) == {"id": "seaglass-2", "result": "added"} and json.load(open(file)) == look)
    ok("or in its place", add("replace", value=json.dumps(dict(look, by="Me"))) == {"id": "seaglass", "result": "added"} and json.load(open(file))["by"] == "Me")
    ok("what is wrong with a theme is said", shelf.refused("theme_add", value='{\n"yobu": 1, "name": "Seaglass",\n"dark": 3 }') == 'Line 3: "dark" has to start with { and end with }.')
    ok("and what is none is refused", shelf.refused("theme_add", id=note["id"]) == "Line 1: A theme starts with { and ends with }." and shelf.refused("theme_add", id="999999") == "the theme is no longer in the history")
    for name in ["../config", "yobu", "nothing", ""]:
        shelf.refused("theme_remove", value=name)
    ok("only a theme is removed", shelf.ask("theme_remove", value="seaglass-2") is None and os.listdir(THEMES) == ["seaglass.json"] and os.path.exists(CONFIG))

    # The commands.
    def rows():
        return {l.split()[0]: " ".join(l.split()[1:]) for l in cli("theme", "list")[1].splitlines()}
    ok("yobu theme list", rows()["yobu"] == "dark light Yobu (in use)" and rows()["seaglass"] == "dark Seaglass", rows())
    ok("yobu theme use", cli("theme", "use", "Seaglass") == (0, "Using Seaglass for dark", ""))
    chosen = shelf.ask("settings_get")["config"]
    ok("a theme with one side leaves the other alone", chosen["theme_source"] == "theme" and (chosen["theme"]["dark"], chosen["theme"]["light"]) == ("seaglass", "yobu"), chosen["theme"])
    ok("and is told apart", rows()["seaglass"] == "dark Seaglass (in use)" and rows()["yobu"] == "dark light Yobu (in use for light)", rows())
    ok("one side of a theme", cli("theme", "use", "blood", "--light")[1] == "Using Blood for light" and rows()["blood"].endswith("(in use for light)"), rows())
    ok("that it has to have", cli("theme", "use", "seaglass", "--light") == (1, "", "yobu: Seaglass has no light side"))
    ok("the wallpaper needs something that makes its colors", cli("theme", "use", "wallpaper")[0] == 1)
    os.makedirs(os.path.dirname(SCHEME))
    json.dump({"mode": "dark", "colours": {"primary": "ffb59d"}}, open(SCHEME, "w"))
    ok("yobu theme use wallpaper", cli("theme", "use", "wallpaper")[0] == 0 and 'theme_source = "auto"' in open(CONFIG).read())
    ok("is the only one in use then", [n for n, r in rows().items() if "in use" in r] == ["wallpaper"], rows())
    os.remove(SCHEME)
    code, blood, _ = cli("theme", "show", "blood")
    ok("yobu theme show", code == 0 and json.loads(blood)["name"] == "Blood")
    ok("yobu theme add", cli("theme", "add", input=blood)[1] == "There already: Blood\nTo use it: yobu theme use blood")
    open("/tmp/theme.json", "w").write("// mine\n" + other)
    ok("asks when the name is taken", cli("theme", "add", "/tmp/theme.json")[0] == 1 and json.load(open(file))["by"] == "Me")
    ok("and does as it is told", cli("theme", "add", "/tmp/theme.json", "--replace")[0] == 0 and json.load(open(file)) == json.loads(other))
    ok("yobu theme check", cli("theme", "check", "/tmp/theme.json") == (0, "Seaglass: dark\nAll colors can be read", ""))
    hard = json.dumps(dict(look, note=1, dark=dict(look["dark"], colors={"muted": "#304050"})))
    code, said, _ = cli("theme", "check", "-", input=hard)
    ok("names what is ignored and what is hard to read", code == 0 and "ignores: note" in said and "Hard to read on the dark side: muted on card, contrast 1." in said, said)
    ok("and where Yobu's own colors step in", said.endswith("\nOn the dark side Yobu uses its own colors for: what could not be kept, questions, why something is off, allowing a plugin, what a plugin changed"), said)
    ok("and the line of a mistake", cli("theme", "check", input='{ "yobu": 1,\n "name": "" }') == (1, "", 'yobu: Line 2: "name" is empty.'))
    open(THEMES + "/broken.json", "w").write("{")
    ok("a broken file is named, the others are there", cli("theme", "list")[2] == "yobu: broken.json: Line 1: The file ends too early." and len(rows()) == 8, cli("theme", "list"))
    json.dump(dict(look, name="Tide"), open(THEMES + "/broken.json", "w"))
    ok("a file changed by hand counts at once", rows()["broken"] == "dark Tide", rows())
    ok("a theme is called by its name too", cli("theme", "use", "tide")[1] == "Using Tide for dark" and rows()["broken"] == "dark Tide (in use)", rows())
    json.dump(dict(look, name="Tide", by="Me"), open(THEMES + "/high-.json", "w"))
    ok("unless that says too little", cli("theme", "remove", "Tide") == (1, "", "yobu: several themes are called Tide. Say which one: broken, high-") and len(os.listdir(THEMES)) == 3)
    ok("the first word of its line does", cli("theme", "remove", "high-") == (0, "Removed high-", "") and sorted(os.listdir(THEMES)) == ["broken.json", "seaglass.json"])
    os.rename(THEMES + "/broken.json", "/tmp/tide.json")
    ok("Yobu's own stands in for a theme that is gone", rows()["yobu"] == "dark light Yobu (in use for dark)", rows())
    os.rename("/tmp/tide.json", THEMES + "/broken.json")
    ok("yobu theme remove", cli("theme", "remove", "Seaglass") == (0, "Removed seaglass", "") and cli("theme", "remove", "seaglass")[0] == 1 and os.listdir(THEMES) == ["broken.json"])
    ok("a wrong command shows the right ones", all(cli("theme", *a)[::2][0] == 2 for a in [(), ("use",), ("add", "x", "--dark"), ("list", "x"), ("paint", "x")]) and "check [FILE]" in cli("theme", "--help")[1])
    shelf.act(sea["id"], "delete")

    # Those of other programs: their own colors where they fit, and a file in Yobu's format.
    t3 = {"version": 1, "name": "Seaglass by T3", "appearance": "light", "accentRole": "ring", "colors": {"canvas": "#f4f8f8", "primary": "#0b7285", "text": "#102a30"}}
    code = {"name": "Seaglass by VS Code", "type": "dark", "colors": {"editor.background": "#0a1420", "button.background": "#5bd0d6"},
            "tokenColors": [{"scope": "string", "settings": {"foreground": "#a5e075"}}]}
    for theirs, side, canvas in [(t3, "light", "#f4f8f8"), (code, "dark", "#0a1420")]:
        text = json.dumps(theirs, indent=2)
        copy(text)
        item = shelf.newest(lambda i: i["metadata"].get("theme", {}).get("name") == theirs["name"], "a theme of another program is one", kind="code")
        ok("with its card", item["metadata"]["theme"][side]["canvas"] == canvas and shelf.bytes(item["id"])[1] == text.encode(), item)
        id = shelf.ask("theme_add", id=item["id"])["id"]
        kept = json.load(open(f"{THEMES}/{id}.json"))
        ok("is kept in Yobu's format", kept["yobu"] == 1 and kept["name"] == theirs["name"] and kept[side]["canvas"] == canvas, kept)
        ok("where nothing has to be put right", cli("theme", "check", f"{THEMES}/{id}.json") == (0, f"{theirs['name']}: {side}\nAll colors can be read", ""))
        shelf.ask("theme_remove", value=id)
        shelf.act(item["id"], "delete")


def portal(wants, moods):
    """The settings portal of a made-up desktop. Answers what changes its mind, and a list of what it was asked.
    `moods` has how many seconds the next answers take, below zero for an error after that time."""
    from gi.repository import Gio, GLib
    name, path, asked, up = "org.freedesktop.portal.Settings", "/org/freedesktop/portal/desktop", [], threading.Event()
    node = Gio.DBusNodeInfo.new_for_xml(f"""<node><interface name="{name}"><method name="Read"><arg type="s" direction="in"/><arg type="s" direction="in"/>
        <arg type="v" direction="out"/></method></interface></node>""")
    bus = Gio.DBusConnection.new_for_address_sync(os.environ["DBUS_SESSION_BUS_ADDRESS"], Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)

    def answer(_bus, sender, _path, _iface, _method, what, call):
        pid = bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetConnectionUnixProcessID", GLib.Variant("(s)", (sender,)), None, 0, -1).unpack()[0]
        # The real one looks at who asks, and may not when that program is locked as the daemon is. What /proc has of such a one is nobody's.
        if os.stat(f"/proc/{pid}/environ").st_uid != os.getuid():
            return call.return_dbus_error("org.freedesktop.DBus.Error.AccessDenied", "Portal operation not allowed")
        asked.append(what.unpack())
        said, mood = wants, moods.pop(0) if moods else 0
        time.sleep(abs(mood))
        if mood < 0:
            return call.return_dbus_error("org.freedesktop.portal.Error.Failed", "made up")
        call.return_value(GLib.Variant("(v)", (GLib.Variant("v", GLib.Variant("u", said)),)))

    def serve():
        here = GLib.MainContext()
        here.push_thread_default()
        bus.register_object(path, node.interfaces[0], answer, None, None)
        bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName", GLib.Variant("(su)", ("org.freedesktop.portal.Desktop", 0)), None, 0, -1)
        up.set()
        GLib.MainLoop.new(here, False).run()

    def change(to, what=("org.freedesktop.appearance", "color-scheme")):
        nonlocal wants
        wants = to
        bus.emit_signal(None, path, name, "SettingChanged", GLib.Variant("(ssv)", (*what, GLib.Variant("u", to))))
        bus.flush_sync()
    threading.Thread(target=serve, daemon=True).start()
    ok("the portal is up", up.wait(5))
    return change, asked


def desktop(shelf):
    """Whether the desktop wants light or dark."""
    ok("without a portal the desktop does not say", shelf.wants == [None], shelf.wants)
    ok("and none is started for somebody who does not follow it", not os.path.exists("/tmp/portal-wanted"))
    settle(shelf, lambda c: c["theme"].update(mode="desktop"))
    until("but for somebody who does", lambda: os.path.exists("/tmp/portal-wanted"))

    def told():
        """What the open shelf is told next."""
        n = len(shelf.wants)
        while len(shelf.wants) == n:
            shelf.line()
        return shelf.wants[n]
    # Slower than any other answer from the bus is waited for.
    moods = [3.5, 3.5]
    change, asked = portal(1, moods)
    ok("a portal that comes later is asked, and may take its time", told() is True and set(asked) == {("org.freedesktop.appearance", "color-scheme")}, asked)
    change(2)
    ok("the shelf hears of a change", told() is False)
    shelf.open()
    ok("a new one hears it at once", shelf.wants == [False])
    time.sleep(0.2)
    before = len(asked)
    change(2)
    until("a signal without news", lambda: len(asked) == before + 1)
    change(2, ("org.freedesktop.appearance", "contrast"))
    change(0)
    ok("is not passed on", told() is None)
    change(2)
    ok("and back", told() is False)
    time.sleep(0.2)
    ok("another setting is not asked about", len(asked) == before + 3, asked)
    moods[:] = [-0.1]
    change(1)
    time.sleep(0.4)
    shelf.open()
    ok("an error is no answer: the last one holds", len(asked) == before + 4 and shelf.wants == [False], asked)
    moods[:] = [-0.4]
    change(1)
    time.sleep(0.2)
    change(1)
    ok("a change during a question that fails is asked about after it", told() is True)
    change(2)
    ok("and back again", told() is False)
    asked.clear()
    return asked


def secret_pictures(shelf, card, known):
    """The preview of a picture that turns out to hold a secret, and of a secret that was shown for a while."""
    settle(shelf, lambda c: c["vision"].update(enabled=False))
    copy(written("password: hunter2hunter2"), "image/png")
    late = shelf.newest(lambda i: not i["sensitive"], "a picture nobody has looked at yet", kind="image")
    path = card(late)["path"]
    settle(shelf, lambda c: c["vision"].update(enabled=True))
    ok("it has a preview", os.path.exists(path) and shelf.ask("vision_command", action="reanalyze", id=late["id"])["queued"])
    until("a picture that holds a secret loses its preview", lambda: shelf.items(kind="image", limit=1)[0]["sensitive"] and not os.path.exists(path))
    path = card(known)["path"]
    shelf.ask("vision_activity", active=True)
    ok("a secret that is shown has one", os.path.exists(path))
    shelf.ask("vision_activity", active=False)
    ok("until the shelf closes", not os.path.exists(path))
    path = card(known)["path"]
    shelf.close()
    until("or is gone", lambda: not os.path.exists(path), 2)
    shelf.open()
    shelf.act(late["id"], "delete")


def test():
    # The keyring comes up after the daemon: until then nothing touches the disk, and nothing is lost.
    daemon = start_daemon()
    status = json.loads(cli("status")[1])
    ok("without a keyring the history says that it is in memory", status["memoryOnly"] and "memory-only" in status["warning"] and not os.path.exists(DB), status)
    copy("copied before the keyring was there")
    start_keyring()
    first = Shelf().items("before the keyring")
    ok("the first clip came along", len(first) == 1 and len(keyring("lookup")) == 32)
    ok("a second daemon stays out", cli("daemon") == (1, "", "yobu: Yobu daemon is already running"))
    shelf = Shelf()
    shelf.seen.add(first[0]["id"])

    # Copies from another application.
    copy("needle in a haystack")
    note = shelf.newest(lambda i: i["kind"] == "text", "copied text is in the history")
    shelf.event("changed")
    copy("https://page.test/a?b=1")
    link = shelf.newest(lambda i: i["kind"] == "url", "a copied link is one")
    copy("password: hunter2hunter2")
    secret = shelf.newest(lambda i: i["sensitive"], "a copied password is covered")
    copy("kT9#vQ2mLx7pW4z!e")
    shelf.newest(lambda i: i["sensitive"], "and so is one that stands alone")
    code = "#include <stdio.h>\nint main(void) {\n  for (int i = 0; i < 10; i++) {\n    printf(\"%d\\n\", i);\n  }\n  return 0;\n}\n"
    copy(code)
    program = shelf.newest(lambda i: i["kind"] == "code", "copied code is code")
    ok("and is handed out as it was copied, the card lays it out itself", program["preview"] == code, program["preview"])
    picture = written("An elephant, 42 kg")
    copy(picture, "image/png")
    image = shelf.newest(lambda i: i["kind"] == "image", "a copied picture is in the history")
    os.mkdir("/tmp/files")
    open("/tmp/files/a.png", "wb").write(written("Seven krill"))
    copy("file:///tmp/files/a.png\r\n", "text/uri-list")
    file = shelf.newest(lambda i: i["kind"] == "file", "a copied file is in the history")

    # Some programs have a picture only as a photo or as the web page had it.
    others = []
    for kind in ["jpeg", "webp"]:
        photo = open("/tmp/e2e/lighthouse." + kind.replace("jpeg", "jpg"), "rb").read()
        copy(photo, "image/" + kind)
        got = shelf.newest(lambda i: i["kind"] == "image" and i["subtitle"] == "image/" + kind, f"a picture as {kind} is in the history")
        shelf.act(got["id"], "copy")
        ok("and comes back as it was", pasted("image/" + kind) == photo)
        others.append(got["id"])

    # The lens, started by the daemon.
    until("the lens has looked at everything", lambda: vision_idle(shelf), 15)
    names = {i["id"]: i for i in shelf.items()}
    ok("the model names the language", names[program["id"]]["metadata"]["language"] == "c" and names[program["id"]]["title"] == "C code", names[program["id"]])
    ok("text in a picture is found", [i["id"] for i in shelf.items("ocr:elephant")] == [image["id"]], shelf.ask("vision_details", id=image["id"]))
    ok("text in a copied file's picture too", [i["id"] for i in shelf.items("krill")] == [file["id"]], shelf.ask("vision_details", id=file["id"]))
    ok("whatever its type", sorted(i["id"] for i in shelf.items("ocr:lighthouse")) == sorted(others), shelf.items(kind="image"))
    shelf.ask("vision_command", action="copy", id=image["id"])
    ok("the text of a picture can be copied", b"elephant" in pasted().lower(), pasted())
    shelf.newest(lambda i: i["kind"] == "text" and "elephant" in i["preview"].lower(), "and is in the history")
    copy(written("my key: AKIA1234567MADEUP890"), "image/png")
    seen = shelf.newest(lambda i: i["kind"] == "image" and i["sensitive"], "a picture of a key is marked")
    ok("and nothing of its text stays", "unavailable" in shelf.refused("vision_details", id=seen["id"]))
    shelf.ask("vision_activity", active=True)
    backlog = shelf.ask("vision_command", action="reindex")["queued"]
    for n, word in enumerate(["harpsichord", "tangerine"]):
        copy(written(word), "image/png")
        shelf.newest(lambda i: i["kind"] == "image", "a picture is copied while the shelf is open")
        # The second one right after the first: another start of the lens.
        until(f"and is looked at, number {n + 1}", lambda: shelf.items("ocr:" + word), 1.9)
    ok("the rest of the history waits until it closes", shelf.ask("vision_command", action="status")["queued"] == backlog > 0, backlog)
    shelf.ask("vision_activity", active=False)
    until("and goes on after", lambda: vision_idle(shelf), 15)
    shelf.ask("vision_command", action="reindex")
    until("the lens runs", lens_state)
    cli("show")
    until("and stands still while the shelf comes in", lambda: lens_state() == "T", 0.3)
    until("but not for long", lambda: vision_idle(shelf), 15)

    marked(shelf, note, secret)
    hostile(daemon, shelf)

    # The shelf's window comes and goes on request.
    for name in ["show", "toggle", "settings", "hide"]:
        ok(f"yobu {name}", cli(name)[0] == 0)
        shelf.event(name)
        # As it does when it comes. Until then nobody has seen it, and the next key does not close it.
        shelf.ask("status")

    # By its time the shelf tells a clip that was deleted and copied again from the one it still has to delete.
    copy("copied before the keyring was there")
    until("a clip copied again keeps its number and gets a new time", lambda: [i for i in shelf.items("before the keyring") if i["id"] == first[0]["id"] and i["createdAt"] > first[0]["createdAt"]])

    # What a card offers.
    head, body = shelf.bytes(image["id"])
    ok("the payload is the copied picture", body == picture and head["mime"] == "image/png")
    before = [i["id"] for i in shelf.items()]
    shelf.act(note["id"], "copy")
    got = pasted()
    ok("a clip goes back to the clipboard", got == b"needle in a haystack", got)
    time.sleep(0.2)
    ok("to the top, and is not captured again", [i["id"] for i in shelf.items()] == [note["id"]] + [i for i in before if i != note["id"]])
    shelf.act(image["id"], "paste")
    ok("a picture comes back byte for byte", pasted("image/png") == picture)
    three = [i["id"] for i in shelf.items() if not i["sensitive"] and i["kind"] != "image"][:3]
    for id in three:
        shelf.act(id, "favorite")
    stars = lambda text="": [i["id"] for i in shelf.items(text, kind="favorite")]
    first, second, third = stars()
    shelf.act(third, "place", value="")
    shelf.act(first, "place", value=second)
    ok("favourites stand where they are put", stars() == [third, second, first] == [i["id"] for i in shelf.items(limit=3)], stars())
    ok("behind nothing but a favourite", all(shelf.refused("action", id=a, action="place", value=b) for a, b in [(image["id"], ""), (first, image["id"]), (first, "x")]) and stars() == [third, second, first])
    for id in three:
        shelf.act(id, "unfavorite")
    shelf.act(note["id"], "favorite")
    shelf.act(note["id"], "rename", value="My needle")
    ok("favourites come first, renamed", shelf.items(limit=1)[0]["title"] == "My needle")
    ok("one kind at a time", [i["id"] for i in shelf.items(kind="url")] == [link["id"]] and [i["id"] for i in shelf.items(kind="favorite")] == [note["id"]])
    ok("opening a link hands over its address", shelf.act(link["id"], "open")["url"] == "https://page.test/a?b=1")
    code_, out, _ = cli("action", note["id"], "copy")
    ok("the command line does the same", code_ == 0 and json.loads(out) == {"action": "copy", "activated": int(note["id"])}, out)
    told = json.loads(cli("query", "--limit", "200")[1])["items"]
    covered = [dict(i, title="Hidden content", preview="") if i["sensitive"] else i for i in shelf.items(limit=200)]
    ok("but does not tell secrets", told == covered and any(i["sensitive"] for i in told), told)
    ok("unless it is asked to", json.loads(cli("query", "--secrets", "--limit", "200")[1])["items"] == shelf.items(limit=200))
    ok("a search finds none of them", shelf.items("hunter2") == json.loads(cli("query", "--secrets", "--query", "hunter2")[1])["items"] == [])
    ok("a bad request says little", shelf.refused("action", id="1", action="sing") == "unsupported clipboard action")
    pasting(shelf, note, image, secret)

    # Settings, with a second editor in the way.
    old = shelf.ask("settings_get")
    ok("without a file the revision is that of an empty one", not os.path.exists(CONFIG) and old["revision"].startswith("af1349b9f5f9a1a6a0404dea36dcc949"), old["revision"])
    old["config"]["retention_days"] = 9
    shelf.ask("settings_update", config=old["config"], base_revision=old["revision"])
    shelf.refused("settings_update", config=old["config"], base_revision=old["revision"])
    ok("settings are on disk", "retention_days = 9" in open(CONFIG).read())
    shortcut(shelf)
    themes(shelf, note)
    questions = desktop(shelf)

    # Previews, from the helper the shelf starts.
    lens = subprocess.Popen([BIN + "/yobu-lens", "preview"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    def card(item):
        print(json.dumps({"id": item["id"], "kind": item["kind"], "w": 340, "h": 278}), file=lens.stdin, flush=True)
        return json.loads(lens.stdout.readline())
    for item in (image, file, *(names[id] for id in others)):
        got = card(item)
        facts = os.stat(got["path"])
        # As large as the card shows it: filling 340 x 278, or whole when that would cut off too much.
        whole, full = sorted((340 / got["width"], 278 / got["height"]))
        k = min(full if whole >= full * 0.8 else whole, 2)
        fits = abs(got["w"] - got["width"] * k) <= 1 and abs(got["h"] - got["height"] * k) <= 1
        ok(f"a preview of the {item['kind']}", fits and facts.st_size == got["w"] * got["h"] * 4 and facts.st_mode & 0o777 == 0o600 and got["previewKind"] == "image", got)
    # The same helper for a program of Windows that knows pictures only as pixels.
    whole = written("Seven krill")
    def apart(what): return subprocess.run([BIN + "/yobu-lens", "pixels"], input=len(what).to_bytes(4, "little") + what, stdout=subprocess.PIPE).stdout
    got = apart(whole); size = [int.from_bytes(got[n:n + 4], "little") for n in (0, 4)]
    ok("a picture is taken apart", size == [int.from_bytes(whole[n:n + 4], "big") for n in (16, 20)] and len(got) == 8 + size[0] * size[1] * 4, size)
    ok("and what is none is not", apart(b"BM" + bytes(200)) == b"" and apart(whole[:len(whole) // 2]) == b"" and apart(b"") == b"")
    shelf.act(image["id"], "delete")
    left = sorted(os.listdir(RUN + "/yobu/previews"))
    ok("a deleted picture takes its preview along", [n.split("-")[0] for n in left] == sorted([file["id"], *others]), left)
    ok("and has no payload any more", card(image).get("error") == "unavailable")
    secret_pictures(shelf, card, seen)
    ok("and only that of a secret", sorted(os.listdir(RUN + "/yobu/previews")) == left)
    lens.stdin.close()
    ok("the preview helper leaves with the shelf", lens.wait(3) == 0)

    # Link previews: nothing without permission, then the way the shelf asks, the address on a line of its own.
    pages = RUN + "/yobu/url-previews"
    refused = subprocess.run([BIN + "/yobu-link"], input="https://page.test/a?b=1\n", capture_output=True, text=True)
    ok("no permission, no network", refused.returncode == 1 and json.loads(refused.stdout) == {"error": "disabled"} and not os.path.exists(pages), refused.stdout)
    ok("the command line says so too", cli("url-preview", link["id"]) == (1, "", "yobu: remote URL previews are disabled"))
    told, hosts = page()
    settle(shelf, lambda c: c["providers"]["url_preview"].update(network=True))
    copy("https://bob:hunter2hunter2@page.test/for-one-only")
    hidden = shelf.newest(lambda i: i["sensitive"], "a link can be a secret", kind="url")
    ok("whose page nobody asks for", cli("url-preview", hidden["id"]) == (1, "", "yobu: " + shelf.refused("url_source", id=hidden["id"])))
    shelf.act(hidden["id"], "delete")
    got = json.loads(cli("url-preview", link["id"])[1] or "{}")
    ok("with permission the page's title and picture come", got["title"] == "Made up, isn't it" and os.path.getsize(got["imagePath"]) == got["w"] * got["h"] * 4 > 0, got)
    ok("and no command line tells its address", not told, told)
    asked = subprocess.Popen([BIN + "/yobu-link"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    print("https://page.test/a?b=1", file=asked.stdin, flush=True)
    ok("the shelf gets the same", json.loads(asked.stdout.readline()) == got)
    local = subprocess.run([BIN + "/yobu-link"], input="https://localhost/\n", capture_output=True, text=True)
    ok("an address in the local network is refused", json.loads(local.stdout) == {"error": "not_public"}, local.stdout)
    shelf.act(link["id"], "delete")
    ok("a deleted link takes its page along", os.listdir(pages) == [])

    # The picture of an X post comes from another service: only with a permission of its own, only when there is one.
    def post(n, *how):
        hosts.clear()
        out = subprocess.run([BIN + "/yobu-link", *how], input=f"https://x.com/some_one/status/{n}?s=46\n", capture_output=True, text=True).stdout
        return [json.loads(x) for x in out.splitlines()], list(hosts)
    got, asked_of = post(20, "early")
    ok("X alone gives the words of a post", [(x["title"], x["description"], x["imagePath"]) for x in got] == [("Some One", "Made up", "")] and asked_of == ["publish.x.com"], (got, asked_of))
    settle(shelf, lambda c: c["providers"]["x_pictures"].update(network=True))
    got, asked_of = post(20, "early")
    ok("with its permission the words come first, then the picture", [x["w"] > 0 for x in got] == [False, True] and got[1]["title"] == "Some One" and asked_of == ["api.fxtwitter.com", "pbs.twimg.com"], (got, asked_of))
    got, asked_of = post(20)
    ok("which stays for the session", len(got) == 1 and got[0]["w"] > 0 and asked_of == [], (got, asked_of))
    got, asked_of = post(21, "early")
    ok("nobody else hears of a post without a picture", len(got) == 1 and got[0]["imagePath"] == "" and asked_of == ["publish.x.com"], (got, asked_of))
    for name in os.listdir(pages):
        os.remove(f"{pages}/{name}")
    copy("https://x.com/some_one/status/40")
    slow = shelf.newest(lambda i: i["preview"].endswith("/40"), "a post is a link", kind="url")
    asked = subprocess.Popen([BIN + "/yobu-link", "early"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    print("https://x.com/some_one/status/40", file=asked.stdin, flush=True)
    ok("the words of a post wait for nothing", json.loads(asked.stdout.readline())["description"] == "Made up" and len(os.listdir(pages)) == 1)
    shelf.act(slow["id"], "delete")
    asked.communicate(timeout=9)
    ok("a picture that comes after its link was deleted stays away", os.listdir(pages) == [], os.listdir(pages))

    # Plugins. The doctor runs one to find out whether this system lets them; what they can and cannot do is in plug.py.
    left = os.listdir("/tmp")
    ok("the doctor has tried a plugin", "sealed plugins   yes" in cli("doctor")[1].split("\n"), cli("doctor"))
    ok("and leaves nothing of it", os.listdir("/tmp") == left, os.listdir("/tmp"))

    # Pausing.
    cli("pause", "--minutes", "1")
    copy("while paused")
    time.sleep(0.2)
    ok("nothing is captured while paused", not shelf.with_word("paused"))
    cli("resume")

    # Stop, and start again. What was copied before a daemon came is not taken: it may be of an excluded application.
    cli("pause")
    copy("vault copied while nobody looked")
    cli("resume")
    kept = shelf.items()
    key = keyring("lookup")
    stop(daemon)
    raw = open(DB, "rb").read()
    ok("the database is private and encrypted", os.stat(DB).st_mode & 0o777 == 0o600 and b"needle" not in raw and b"SQLite format" not in raw)
    daemon = start_daemon()
    shelf = Shelf()
    again = shelf.items()
    ok("everything is still there", again == kept and shelf.items("needle")[0]["title"] == "My needle", [(a, b) for a, b in zip(kept, again) if a != b] or (len(kept), len(again)))
    ok("with the same key", keyring("lookup") == key)
    until("what the desktop wants is asked again", lambda: shelf.open() or shelf.wants == [False])
    ok("once", len(questions) == 1, questions)
    ok("the text found in pictures as well", [i["id"] for i in shelf.items("ocr:krill")] == [file["id"]] and shelf.bytes(program["id"])[1] == code.encode())
    ok("previews do not outlive the daemon", not os.path.exists(RUN + "/yobu/previews") and not os.path.exists(pages))
    shelf.act(0, "clear")
    ok("clearing leaves the favourites", [i["id"] for i in shelf.items()] == [note["id"]])
    stop(daemon)
    late = cli("ask-portal")
    ok("what the desktop wants is no error when the daemon went meanwhile", late == (0, "", ""), late)

    long_texts(code)
    for part in (sources, hide, smooth, systemd, allow, apps, threads, everything, made, update):
        part.test(sys.modules["__main__"])
    unreadable_history()
    damaged_history()
    if "OLD_KEY" in os.environ:
        old_history()
    log = open("/tmp/daemon.log").read()
    log = log.replace("yobu: warning: Secret Service unavailable; clipboard history is memory-only (no Secret Service is running)\n", "", 1)
    log = log.replace("yobu: warning: History is memory-only: clipboard history cannot be opened with this key\n", "", 1)
    log = log.replace("yobu: warning: clipboard history could not be read and is tried again\n", "")
    log = log.replace("yobu: warning: clipboard history was damaged and has a new file\n", "")
    log = log.replace("yobu: warning: clipboard history was damaged and has a new file: 2 lost their content; the damaged file is kept for 14 days as yobu.db-damaged\n", "", 2)
    log = log.replace("yobu: warning: clipboard history was damaged and has a new file: 1 picture is analyzed again; the damaged file is kept for 14 days as yobu.db-damaged\n", "", 1)
    log = log.replace("yobu: warning: clipboard history is damaged and cannot get a new file: the disk is full\n", "", 1)
    log = log.replace("yobu: warning: clipboard history is damaged and cannot get a new file: clipboard history is damaged\n", "", 2)
    log = log.replace("yobu: the disk is full\n", "", 3)
    log = log.replace("yobu: warning: History is memory-only: clipboard history is damaged\n", "", 2)
    log = log.replace("yobu: Hyprland did not say which window has the focus; a copy was left out\n", "", 1)
    for line, times in EXPECTED:
        log = log.replace(line + "\n", "", times)
    ok("the log says nothing about clips", not any(w in log for w in ["needle", "page.test", "hunter2", "elephant", "/tmp/files", "vault", "Seaglass", "seaglass", "lantern"]))
    ok("and nothing else went wrong", log == "", log)
    print(f"{checks} checks passed in {time.monotonic() - began:.1f} s")


def long_texts(code):
    """Behind its first 16 KiB a text is judged in steps, and covered meanwhile. `slow` is made to take long: a third of a second."""
    daemon = start_daemon()
    shelf = Shelf()
    line, slow = "olive window 4711 along the quiet harbour\n", "pwd:papwd:" * 150000
    def covered():
        return {i["id"] for i in shelf.items() if i["sensitive"]}
    # A favourite would be the first of them all.
    note = shelf.items()[0]["id"]
    shelf.act(note, "unfavorite")
    copy(line * 20000 + "password = Tr0ub4dor-made-up-9\n")
    secret = shelf.newest(lambda i: i["size"] > 800000, "a long text is in the history")["id"]
    copy(line * 20000)
    shelf.newest(lambda i: i["size"] == 840000 and not i["sensitive"], "one without a secret is readable")
    ok("one with a password at its end is covered", covered() == {secret})
    # The card of a theme shows its name and colors, that of a covered one does not.
    theme = {"yobu": 1, "name": "Seaglass", "dark": {"canvas": "#0a1420", "accent": "#5bd0d6"}, "notes": [line.strip()] * 500}
    copy(json.dumps(theme))
    shelf.newest(lambda i: not i["sensitive"] and "theme" in i["metadata"], "a long theme is one")
    copy(json.dumps({**theme, "end": "password = Tr0ub4dor-made-up-9"}))
    leaky = shelf.newest(lambda i: i["sensitive"] and i["size"] > 16384, "a password behind it covers it too")
    until("and its colors", lambda: covered() == {secret, leaky["id"]} and [i["metadata"].get("theme") for i in shelf.items() if i["id"] == leaky["id"]] == [None])
    shelf.act(leaky["id"], "delete")
    copy(code * 300)
    until("the model names the language of a long one too", lambda: shelf.items(limit=1)[0]["metadata"].get("language") == "c")

    copy(slow + " 1")
    busy = shelf.newest(lambda i: i["size"] > 1000000, "a text that takes long is there at once")["id"]
    ok("and covered until it is judged", busy in covered())
    shelf.act(busy, "favorite")
    shelf.act(busy, "copy")
    ok("it can be pasted meanwhile", pasted() == (slow + " 1").encode())
    until("and is readable in the end", lambda: covered() == {secret})
    shelf.act(busy, "unfavorite")
    many = []
    for n in "2345":
        copy(slow + " " + n)
        many.append(shelf.newest(lambda i: i["size"] > 1000000, "the next ones wait for each other")["id"])
    shelf.act(many.pop(), "delete")
    ok("most of them are covered", len(covered() & set(many)) > 1)
    daemon.kill()
    daemon.wait()
    daemon = start_daemon()
    shelf = Shelf()
    ok("still when the daemon was killed over it", covered() & set(many) and secret in covered())
    until("the next one goes on with them", lambda: covered() == {secret})
    ok("none is lost", set(many) < {i["id"] for i in shelf.items()})
    shelf.act(busy, "delete")
    shelf.act(note, "favorite")
    shelf.act(0, "clear")
    stop(daemon)


def unreadable_history():
    """A database that the key in the keyring does not open: Yobu works all the same, and leaves it alone."""
    good, bad = open(DB, "rb").read(), os.urandom(65536)
    open(DB, "wb").write(bad)
    daemon = start_daemon()
    status = json.loads(cli("status")[1])
    ok("the daemon says what is wrong with the history", status["memoryOnly"] and "cannot be opened with this key" in status["warning"], status)
    ok("and that it is not the keyring", "secret-service ok" in cli("doctor")[1], cli("doctor"))
    shelf = Shelf()
    told = cli("clear")
    ok("clearing tells that the file is not cleared", told == (1, "", "yobu: only the history in memory is cleared: the history file cannot be used now"), told)
    copy("copied beside it")
    shelf.newest(lambda i: i["title"] == "copied beside it", "clips are kept in memory")
    ok("the file stays as it is", open(DB, "rb").read() == bad and not os.path.exists(DB + "-wal"))
    open(DB, "wb").write(good)
    until("the right file is opened by itself", lambda: not shelf.ask("status")["memoryOnly"])
    ok("and gets the clips", [i["title"] for i in shelf.items()] == ["My needle", "copied beside it"], shelf.items())
    stop(daemon)


def damaged_history():
    """Damaged pages cost the clips on them: the others get a new file. Too many of them cost the history."""
    os.remove(DB)
    daemon = start_daemon()
    shelf = Shelf()
    until("a new history begins", lambda: not shelf.ask("status")["memoryOnly"])
    for i in range(9):
        copy(f"small clip {i}")
    copy(written("Twelve walnuts") + os.urandom(400000), "image/png")
    picture = shelf.newest(lambda i: i["kind"] == "image", "a picture of a hundred pages")
    until("which is looked at", lambda: vision_idle(shelf), 15)
    text = "large " * 70000
    copy(text)
    large = shelf.newest(lambda i: i["size"] == 420000 and not i["sensitive"], "a text of a hundred pages")
    shelf.act(large["id"], "favorite")
    stop(daemon)

    good = open(DB, "rb").read()
    pages = len(good) // 4096
    kept = DB + "-damaged"
    # Behind the pages that say which tables there are, and the first ones of each.
    most = range(50, pages)
    ok("which is most of it", pages > 200, pages)
    def damage(*damaged):
        bad = bytearray(good)
        for page in damaged:
            bad[page * 4096 + 100:page * 4096 + 200] = os.urandom(100)
        for end in ["-wal", "-shm", "-damaged"]:
            if os.path.exists(DB + end):
                os.remove(DB + end)
        open(DB, "wb").write(bad)
        return bad
    def heal(*damaged):
        with open(DB, "r+b") as f:
            for page in damaged:
                f.seek(page * 4096)
                f.write(good[page * 4096:page * 4096 + 4096])
    lost = "the content of this clip was lost with a damaged page of the history file"
    def comes(text, what):
        copy(text)
        until(what, lambda: text in [i["title"] for i in shelf.items()])

    # What can be read again a moment later was not damaged.
    damage(pages - 20, pages - 150)
    daemon = start_daemon()
    shelf = Shelf()
    before = shelf.items()
    later = threading.Timer(0.6, heal, [pages - 20, pages - 150])
    later.start()
    ok("a fault that passes costs nothing", shelf.bytes(large["id"])[1] == text.encode() and shelf.items() == before and all(shelf.bytes(i["id"])[1] for i in before), before)
    ok("and is no reason to warn", shelf.ask("status")["warning"] is None and not os.path.exists(kept), shelf.ask("status"))
    later.join()
    stop(daemon)

    two = damage(pages - 20, pages - 150)
    daemon = start_daemon()
    shelf = Shelf()
    before = shelf.items()
    ok("a clip without its content is not handed out", shelf.refused("payload", id=large["id"]) == lost)
    ok("but stays in the list, and the others are whole", shelf.items() == before and len(before) == 11 and all(shelf.bytes(i["id"])[1] for i in before[2:]), before)
    ok("the damaged file is kept", os.stat(kept).st_mode & 0o777 == 0o600 and open(kept, "rb").read() == two)
    ok("and what is lost is said", shelf.ask("status")["warning"] == shelf.ask("query")["warning"] == "Clipboard history was damaged: 2 lost their content", shelf.ask("status"))
    shelf.ask("vision_command", action="reindex")
    until("a picture without its content is done with", lambda: vision_idle(shelf), 5)
    copy(text)
    whole = shelf.newest(lambda i: i["size"] == 420000 and shelf.reply("payload", id=i["id"])["ok"] and shelf.f.read(420000), "a clip that is copied again is whole")
    ok("the same one", whole["id"] == large["id"] and whole["favorite"] and [i["id"] for i in shelf.items() if i["size"] == 420000] == [whole["id"]], whole)
    ok("in the file", shelf.ask("status")["items"] == 11 and not shelf.ask("status")["memoryOnly"], shelf.ask("status"))
    shelf.act(picture["id"], "delete")
    ok("the other one can be deleted", picture["id"] not in [i["id"] for i in shelf.items()])
    ok("and is not in the damaged file either", not os.path.exists(kept))
    ok("and the rest be cleared", cli("clear")[0] == 0 and [i["id"] for i in shelf.items()] == [large["id"]], shelf.items())
    stop(daemon)
    daemon = start_daemon()
    shelf = Shelf()
    ok("which does not come back", [i["id"] for i in shelf.items()] == [large["id"]] and shelf.items("clip") == [], shelf.items())
    stop(daemon)

    # The first pages belong to the tables and indexes that every clip needs, one page each.
    for page in [3, 4, 13, 14, 15, 18, 19, 20, 24, 25, 26, 28, 29]:
        damage(page)
        daemon = start_daemon()
        shelf = Shelf()
        ok(f"with page {page} damaged all clips are there", len(shelf.items()) == 11 and len(shelf.with_word("small")) == 9, shelf.items())
        # Where nobody knows any more what was covered, a search finds a text only when it has been judged again.
        small = until("and are found", lambda: (lambda got: got if len(got) == 9 else None)(shelf.items("small")), 5)
        shelf.act(small[4]["id"], "copy")
        ok("an old one can be copied", pasted() == small[4]["title"].encode())
        if page in (14, 19):
            copy(written(f"Walnuts and page {page}"), "image/png")
            until("so can a picture", lambda: len(shelf.items(kind="image")) == 2)
            until("which is not looked at for ever", lambda: vision_idle(shelf), 15)
        comes(f"copied with page {page} damaged", "and new ones come")
        if page in (13, 14, 18):
            ok("clearing works", cli("clear")[0] == 0 and [i["id"] for i in shelf.items()] == [large["id"]], shelf.items())
            comes("copied after clearing", "and then a copy")
        left = [i["id"] for i in shelf.items()]
        stop(daemon)
        daemon = start_daemon()
        shelf = Shelf()
        ok("all of it in the file", [i["id"] for i in shelf.items()] == left and not shelf.ask("status")["memoryOnly"], shelf.items())
        stop(daemon)

    # Without room for a new file the old one stays in use. A full disk is no damage. This history has a small disk of its own.
    os.mkdir("/tmp/small/yobu")
    open("/tmp/small/yobu/yobu.db", "wb").write(two)
    daemon = start_daemon(XDG_DATA_HOME="/tmp/small")
    shelf = Shelf()
    full = lambda: open("/tmp/daemon.log").read().count("\nyobu: the disk is full")
    copy(written("Walnuts on a full disk"), "image/png")
    until("a picture is copied and taken by the lens while there is room", lambda: len(shelf.items(kind="image")) == 2 and shelf.ask("vision_command", action="status")["running"])
    def fill():
        # As much as there is: the daemon may take some of it meanwhile.
        room, file = os.statvfs("/tmp/small"), os.open("/tmp/small/full", os.O_WRONLY | os.O_CREAT, 0o600)
        os.write(file, bytes(room.f_bavail * room.f_frsize))
        os.close(file)
    fill()
    until("but not for what is in it", lambda: full() == 1, 15)
    ok("a damaged clip is not handed out", shelf.refused("payload", id=large["id"]) == "clipboard history is damaged")
    copy("copied to a full disk")
    until("a copy that finds no room is left out", lambda: full() == 2)
    ok("the history stays", len(shelf.items()) == 12 and not shelf.ask("status")["memoryOnly"], shelf.ask("status"))
    os.remove("/tmp/small/full")
    comes("copied when there is room again", "and takes the next one")
    until("and what was in the picture", lambda: vision_idle(shelf) and len(shelf.items("walnuts disk")) == 1)
    copy("pwd:papwd:" * 150000)
    slow = lambda: [i for i in shelf.items() if i["size"] == 1500000]
    until("a long text is copied while there is room", slow)
    fill()
    until("but not for what comes of judging it", lambda: full() == 3)
    ok("it stays covered", slow()[0]["sensitive"])
    os.remove("/tmp/small/full")
    until("until that can be saved", lambda: not slow()[0]["sensitive"])
    ok("which was said once", full() == 3)
    shelf.act(slow()[0]["id"], "delete")
    stop(daemon)
    daemon = start_daemon(XDG_DATA_HOME="/tmp/small")
    shelf = Shelf()
    ok("then there is a new file too", shelf.refused("payload", id=large["id"]) == lost and len(shelf.items()) == 13, shelf.items())
    stop(daemon)
    ok("and nothing is left of making it", sorted(os.listdir("/tmp/small/yobu")) == ["yobu.db", "yobu.db-damaged"], os.listdir("/tmp/small/yobu"))

    bad = damage(*most)
    daemon = start_daemon()
    status = json.loads(cli("status")[1])
    shelf = Shelf()
    ok("a history that is damaged all over is left alone", status["memoryOnly"] and status["warning"] == "History is memory-only: clipboard history is damaged", status)
    ok("the doctor says so too", "storage      History is memory-only: clipboard history is damaged" in cli("doctor")[1], cli("doctor"))
    copy("copied beside it")
    beside = shelf.newest(lambda i: i["title"] == "copied beside it", "clips are kept in memory")
    told = shelf.refused("action", id=beside["id"], action="delete")
    ok("deleting one tells that the file is out of reach", told == "the clip is deleted from memory only: the history file, which cannot be used now, may have it too" and shelf.items() == [], told)
    told = shelf.refused("vision_command", action="clear")
    ok("and so does forgetting what is in pictures", told.startswith("this is forgotten in memory only"), told)
    ok("the file stays as it is", open(DB, "rb").read() == bad)
    told = cli("clear")
    ok("clearing asks before favourites are lost with it", told == (1, "", "yobu: some favorites cannot be read and would be lost; clear once more within a minute to go on without them") and open(DB, "rb").read() == bad, told)
    ok("and goes on when it is meant", cli("clear")[0] == 0 and shelf.items() == [], shelf.items())
    comes("copied after clearing", "then it is used again")
    stop(daemon)
    daemon = start_daemon()
    shelf = Shelf()
    ok("and nothing else comes back", [i["title"] for i in shelf.items()] == ["copied after clearing"] and shelf.ask("status")["warning"] is None, shelf.items())
    stop(daemon)

    damage(*most)
    daemon = start_daemon()
    shelf = Shelf()
    ok("it is damaged all over once more", shelf.ask("status")["memoryOnly"])
    copy("copied beside it")
    shelf.newest(lambda i: i["title"] == "copied beside it", "and a clip kept in memory")
    heal(*most)
    until("a file that can be read again is used again", lambda: not shelf.ask("status")["memoryOnly"], 40)
    ok("with all that was in it, and what was copied meanwhile", sorted(i["title"] for i in shelf.items()) == sorted([i["title"] for i in before] + ["copied beside it"]), shelf.items())
    stop(daemon)
    os.remove(DB)


def old_history():
    """A copy of a database the older Rust program wrote."""
    for end in ["", "-wal", "-shm"]:
        if os.path.exists(DB + end):
            os.remove(DB + end)
    open(DB, "wb").write(open("/tmp/old.db", "rb").read())
    keyring("clear")
    # `secret-tool` only stores text, so this goes over the bus.
    from gi.repository import Gio, GLib
    bus, path = Gio.bus_get_sync(Gio.BusType.SESSION), "/org/freedesktop/secrets"
    def call(path, method, args):
        return bus.call_sync("org.freedesktop.secrets", path, *("org.freedesktop.Secret." + method).rsplit(".", 1), args, None, 0, -1).unpack()
    session = call(path, "Service.OpenSession", GLib.Variant("(sv)", ("plain", GLib.Variant("s", ""))))[1]
    names = GLib.Variant("a{ss}", {"service": "dev.yobu.database", "username": "sqlcipher"})
    call(path + "/collection/login", "Collection.CreateItem", GLib.Variant("(a{sv}(oayays)b)", (
        {"org.freedesktop.Secret.Item.Attributes": names}, (session, b"", bytes.fromhex(os.environ["OLD_KEY"]), "text/plain"), True)))
    daemon = start_daemon()
    shelf = Shelf()
    status = shelf.ask("status")
    ok("the older history opens", not status["memoryOnly"] and status["items"] > 0, status)
    items = shelf.items(limit=1000)
    with_bytes = [i for i in items if not i["placeholder"]]
    for i in with_bytes[:200]:
        ok("its clips have their bytes", len(shelf.bytes(i["id"])[1]) == i["size"], i["id"])
    word = next(w for i in items for w in i["title"].split() if w.isalpha() and len(w) > 3)
    ok("searching it works", len(shelf.items(word)) > 0)
    copy("added by the new program")
    new = until("it takes new clips", lambda: shelf.items("added by the new"))[0]
    stop(daemon)
    daemon = start_daemon()
    ok("and keeps them", Shelf().items("added by the new")[0]["id"] == new["id"])
    stop(daemon)
    print(f"older history: {status['items']} items, {status['bytes']} bytes")


def measure():
    apps.world(sys.modules["__main__"])
    daemon = apps.daemon_of(sys.modules["__main__"])
    start_keyring()
    shelf = Shelf()
    for i in range(1000):
        copy(f"clip {i} with some words of its own: {base64.b32encode(os.urandom(40)).decode().lower()}")
        shelf.event("changed")
    until("the lens is done", lambda: vision_idle(shelf), 30)
    time.sleep(3)
    ok("1000 clips are there", shelf.ask("status")["items"] == 1000)

    def times(what, n, f):
        got = []
        for _ in range(n):
            t = time.perf_counter()
            f()
            got.append((time.perf_counter() - t) * 1000)
        got.sort()
        print(f"{what}: median {statistics.median(got):.2f} ms, p95 {got[int(n * 0.95)]:.2f} ms ({n} times)")

    # A connection that is not the shelf's, and answers as bytes: the time is the daemon's, not Python's.
    plain = Shelf(False)
    def raw(**params):
        plain.s.sendall(json.dumps({"method": "query", "params": params}).encode() + b"\n")
        return plain.f.readline()
    ok("a full page", raw(query="", limit=100).count(b'"createdAt"') == 100)
    times("query, 100 items", 200, lambda: raw(query="", limit=100))
    times("search, 100 items", 200, lambda: raw(query="clip wor", limit=100))
    times("query, 1000 items", 50, lambda: raw(query="", limit=1000))

    n = [0]
    def visible():
        n[0] += 1
        text = f"fresh {n[0]} {time.time()}"
        subprocess.Popen(["wl-copy", text])
        want = f'"title":"{text}"'.encode()
        while want not in raw(query="", limit=1):
            pass
    times("copy to visible in a query, wl-copy's own start included", 50, visible)
    until("the lens is done", lambda: vision_idle(shelf), 30)
    time.sleep(3)

    def facts():
        rollup = dict(l.split()[:2] for l in open(f"/proc/{daemon.pid}/smaps_rollup").readlines()[1:])
        return "  ".join(f"{k} {int(rollup[k + ':']) / 1024:.1f} MiB" for k in ["Rss", "Pss", "Private_Dirty"])
    def switches():
        return sum(int(l.split()[1]) for l in open(f"/proc/{daemon.pid}/status") if "ctxt" in l)
    def idle():
        from_ = switches()
        time.sleep(20)
        return switches() - from_
    print(f"wake-ups in 20 s of doing nothing: {idle()}")
    print("memory with 1000 clips:", facts())
    apps.measure(sys.modules["__main__"], shelf, facts, idle)
    everything.measure(sys.modules["__main__"], Shelf())
    stop(daemon)


def only():
    """`only threads`: this part alone, while one writes it."""
    daemon = start_daemon()
    start_keyring()
    stop(daemon)
    for part in sys.argv[2:]:
        globals()[part].test(sys.modules["__main__"])
    print(f"{checks} checks passed in {time.monotonic() - began:.1f} s, in {' '.join(sys.argv[2:])} alone")


world()
# The right to read the daemon's memory use is this script's alone.
libc.prctl(47, 4, 0, 0, 0)
{"measure": measure, "only": only}.get(sys.argv[1] if len(sys.argv) > 1 else "", test)()
