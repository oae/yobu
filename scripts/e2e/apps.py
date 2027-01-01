"""Applications from their files to the call to systemd, with the real programs. `t` is e2e.py with its helpers. Every application here is
made up: the daemon is not told of the folders of this computer."""
import json, os, re, shutil, socket, statistics, subprocess, threading, time
import allow, image, systemd

NAME, AT = "yobu/app.yobu.applications", "/tmp/apps"
BIN, SYSTEM = AT + "/bin", AT + "/system/applications"
CHANGED, FAILED, GONE, NO_ACTION = "Application changed. Nothing started.", "Couldn’t start this application.", "Couldn’t go to that window.", "Couldn’t complete this action."
BROKEN = "The plugin's answer is broken."


def entry(name="Made up", run="lighthouse", more="", **keys):
    return f"[Desktop Entry]\nType=Application\nName={name}\nExec={run}\n" + "".join(f"{k.replace('_', '-')}={v}\n" for k, v in keys.items()) + more


# The properties of a unit, each with its type on the bus: systemd refuses a call with another one.
TYPES = {"Description": "s", "Type": "s", "ExitType": "s", "CollectMode": "s", "Slice": "s", "PartOf": "as", "After": "as", "IgnoreSIGPIPE": "b", "LogLevelMax": "i", "SyslogLevel": "i",
         "WorkingDirectory": "s", "Environment": "as", "ExecStartEx": "a(sasas)"}


def unit(title, path, words, folder="", token=""):
    """What systemd is asked for, and nothing else. scripts/start-check.py asks the real one for the same."""
    more = {"WorkingDirectory": folder} if folder else {}
    if token:
        more["Environment"] = ["XDG_ACTIVATION_TOKEN=" + token, "DESKTOP_STARTUP_ID=" + token]
    return {"Description": title, "Type": "exec", "ExitType": "cgroup", "CollectMode": "inactive-or-failed", "Slice": "app.slice", "PartOf": ["graphical-session.target"], "After": ["graphical-session.target"],
            "IgnoreSIGPIPE": False, "LogLevelMax": 5, "SyslogLevel": 5, **more, "ExecStartEx": [(path, words, ["no-env-expand"])]}


def put(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if os.path.lexists(path):
        os.unlink(path)
    open(path, "wb").write(text if isinstance(text, bytes) else text.encode())


def anew(**files):
    """These and no others, all of them the system's."""
    for folder in (MINE, SYSTEM):
        shutil.rmtree(folder, ignore_errors=True)
        os.makedirs(folder)
    for name, text in files.items():
        put(f"{SYSTEM}/{name}.desktop", text)


class Hyprland:
    """Says which windows are open, and writes down what it is asked to do."""

    def __init__(self, t):
        self.windows, self.steps, path = [], [], t.RUN + "/hypr/made-up/.socket.sock"
        os.makedirs(os.path.dirname(path), exist_ok=True)
        if os.path.exists(path):
            os.remove(path)
        self.s = socket.socket(socket.AF_UNIX)
        self.s.bind(path)
        self.s.listen()
        threading.Thread(target=self.answer, daemon=True).start()

    def answer(self):
        while True:
            try:
                asked = self.s.accept()[0]
            except OSError:
                return
            what = asked.recv(4096).decode()
            if "dispatch" in what:
                self.steps.append(what)
            asked.sendall(b"ok" if "dispatch" in what else json.dumps(self.windows).encode() if what == "j/clients" else b"{}")
            asked.close()

    def has(self, *windows):
        self.windows = [{"address": a, "class": c, "initialClass": c, "title": "a marker in a title", "at": [0, 0], "size": [800, 600], "workspace": {"id": 1, "name": "1"}, "floating": False} for a, c in windows]


def daemon_of(t):
    return t.start_daemon(XDG_DATA_DIRS=AT + "/system", PATH=BIN, LANG="tr_TR.UTF-8", XDG_CURRENT_DESKTOP="Hyprland")


def world(t):
    global MINE
    MINE = t.HOME + "/.local/share/applications"
    # None of them ever runs here: who runs one leaves a file.
    for name in ("lighthouse", "harbour", "made-term", "xdg-open"):
        put(f"{BIN}/{name}", f"#!/bin/sh\n/usr/bin/touch {AT}/ran\n")
        os.chmod(f"{BIN}/{name}", 0o755)
    anew()


def drawn(shelf, one, **more):
    """What the shelf gets: the answer, its lines, and the card of each application by its id."""
    got, body = allow.data_of(shelf, one, **more)
    lines = body.decode().split("\n")[:-1]
    return got, lines, {line.split("\t")[0]: card for line, card in zip(lines, got.get("apps", []))}


def start(shelf, one, id, digest, action="start", value=""):
    """What the shelf hears: None when it went well, else the sentence. And what systemd was asked for meanwhile."""
    systemd.here.apps.clear()
    got = shelf.reply("start", plugin=one["plugin"], turn=one["turn"], name=id, digest=digest, action=action, value=value)
    return got["error"], [(p["ExecStartEx"][0][0], p["ExecStartEx"][0][1]) for _, _, p in systemd.here.apps]


def test(t):
    world(t)
    before = os.path.getsize("/tmp/daemon.log")
    daemon, hypr = daemon_of(t), Hyprland(t)
    shelf = t.Shelf()
    one = first_look(t, shelf)
    for part in (reading, drawn_only, the_call, windows, not_for_everybody, one_at_a_time, nosy, links, about, no_second_way):
        anew()
        hypr.has()
        systemd.here.job = "done"
        one = part(t, shelf, one, hypr) or one
    children = [c for c in (open(f"/proc/{p}/cmdline").read() for p in systemd.children(daemon.pid)) if c]
    t.ok("nothing here has run a program", not os.path.exists(AT + "/ran") and all(c.startswith(t.BIN + "/yobu") for c in children), children)
    shelf.close()
    t.stop(daemon)
    hypr.s.shutdown(socket.SHUT_RDWR)
    hypr.s.close()
    log = open("/tmp/daemon.log").read()[before:]
    t.ok("the log says nothing about applications", log == "", log)


def first_look(t, shelf):
    """It comes with Yobu, but it has code, so a person has to say yes to it."""
    r = allow.rows(shelf)["Applications"]
    t.ok("Applications asks before it does anything", (r["name"], r["state"], r["why"]) == (NAME, "ask", "Look at it first."), r)
    t.ok("until then it is no source", t.cli("show", "applications") == (1, "", "yobu: Applications is switched off.") and NAME not in [s["name"] for s in shelf.ask("sources")["sources"]], t.cli("show", "applications"))
    t.ok("nor can it be switched on without a look", shelf.refused("plugin_switch", plugin=r["plugin"], turn=r["turn"], active=True) == "Look at it first.")
    page, _ = allow.look(shelf, NAME)
    t.ok("its page says what its code sees", page["look"] != 0 and [f["name"] for f in page["files"]] == ["plugin.json", allow.OWN_IMAGE] and "It sees the names, search words and kinds of your applications" in page["says"][0], page)
    one = allow.allow(shelf, page)
    t.ok("a yes makes it the last source", [s["name"] for s in shelf.ask("sources")["sources"]][-1] == NAME and allow.rows(shelf)["Applications"]["state"] == "on", shelf.ask("sources"))
    got, lines, _ = drawn(shelf, one)
    t.ok("without any application there is no line, but an answer", lines == [] and got["size"] == 0 and len(got["digest"]) == 64 and "apps" not in got, got)
    return one


def reading(t, shelf, one, hypr):
    anew(**{
        "lighthouse": entry("Lighthouse", "lighthouse %U", more="\n[Desktop Action new]\nName=New lamp\nExec=lighthouse --new\n\n[Desktop Action gone]\nName=Gone\nExec=not-there\n",
                            **{"Name[tr]": "Fener", "GenericName": "Lamp", "Keywords": "beam;sea;", "Comment": "Shows the way", "Categories": "X-Odd;Game;", "Icon": "lamp", "StartupWMClass": "Made-Up", "Actions": "new;gone;"}),
        "harbour": entry("Harbour", "harbour", Categories="Network;"), "sub/pier": entry("Pier"),
        "hidden": entry("Hidden", NoDisplay="true"), "gone": entry("Gone", "not-there"), "odd": b"\xff\xfe\0[Desktop Entry]\n", "tty": entry("In a terminal", Terminal="true"), "line": entry("A bad line", 'lighthouse "a'),
    })
    put(MINE + "/harbour.desktop", entry("Harbour of mine", "harbour", Categories="Network;"))
    put(MINE + "/boat.desktop", entry("Boat", Categories="Office;"))
    hypr.has(("0xa1", "Made-Up"), ("0xb2", "someone.else"))
    got, lines, cards = drawn(shelf, one)
    t.ok("they stand by name, each under a heading", lines == ["boat\tBoat\t\tWork", "lighthouse\tFener\tLamp beam sea\tGames", "harbour\tHarbour of mine\t\tInternet", "sub-pier\tPier\t\t-"], lines)
    lamp = cards["lighthouse"]
    t.ok("the card has the rest", (lamp["note"], lamp["icon"], lamp["windows"], lamp["window"], lamp["acts"]) == ("Shows the way", "lamp", 1, "0xa1", [{"id": "new", "title": "New lamp"}]), lamp)
    t.ok("and whose file it is", [c["own"] for c in got["apps"]] == [2, 0, 1, 0], got["apps"])
    hypr.has(("0xa1", "Made-Up"), ("0xb2", "lighthouse"))
    again, lines, _ = drawn(shelf, one, digest=got["digest"])
    t.ok("the list is handed over once, the cards each time", lines == [] and again["digest"] == got["digest"] and (again["apps"][1]["windows"], again["apps"][1]["window"]) == (2, "") and again["apps"][0] == got["apps"][0], again)
    put(BIN + "/made-term", "#!/bin/sh\n")
    os.chmod(BIN + "/made-term", 0o755)
    put(SYSTEM + "/made-term.desktop", entry("Made terminal", "made-term --one", Categories="TerminalEmulator;", **{"X-TerminalArgExec": "--run"}))
    _, lines, cards = drawn(shelf, one, digest=got["digest"])
    t.ok("one more file is another list, and with a terminal there is what needs one", [l.split("\t")[0] for l in lines] == ["boat", "lighthouse", "harbour", "tty", "made-term", "sub-pier"], lines)
    t.ok("that is started in it", start(shelf, one, "tty", cards["tty"]["digest"]) == (None, [(BIN + "/made-term", ["made-term", "--one", "--run", "lighthouse"])]), systemd.here.apps)


def drawn_only(t, shelf, one, hypr):
    """Between the drawing and Enter somebody changes the file: only the bytes that were drawn ever start."""
    path, other, same = SYSTEM + "/made.up.desktop", AT + "/other.desktop", AT + "/same.desktop"
    plain, yes = entry(), (None, [(BIN + "/lighthouse", ["lighthouse"])])
    bad = entry(run="harbour")

    def case(what, change, want=(CHANGED, []), id="made.up", before=lambda: None, action="start"):
        anew(**{"made.up": plain})
        put(other, bad)
        put(same, plain)
        before()
        cards = drawn(shelf, one)[2]
        change()
        got = start(shelf, one, id, cards[id]["digest"] if id in cards else "0" * 64, action)
        t.ok(f"the file at Enter: {what}", got == want, got)

    def in_place():
        # The same length and the same times.
        was = os.stat(path)
        with open(path, "r+") as f:
            text = f.read().replace("Exec=lighthouse", "Exec=harbour\n#a")
            f.seek(0)
            f.write(text)
        os.utime(path, ns=(was.st_atime_ns, was.st_mtime_ns))
        t.ok("it looks as it did", (os.stat(path).st_size, os.stat(path).st_mtime_ns) == (was.st_size, was.st_mtime_ns))

    def link(to):
        os.unlink(path)
        os.symlink(to, path)

    def make(what):
        os.unlink(path)
        what(path)

    def append(to, text):
        with open(to, "a") as f:
            f.write(text)
    case("as it was", lambda: None, yes)
    case("only touched", lambda: os.utime(path), yes)
    case("a line more", lambda: append(path, "# one more\n"))
    case("other bytes, the same length and time", in_place)
    case("replaced", lambda: (put(path + ".new", bad), os.rename(path + ".new", path)))
    case("removed", lambda: os.unlink(path))
    case("a link to another one", lambda: link(other))
    case("a link to one with the same bytes", lambda: link(same), yes)
    case("a link to nothing", lambda: link(AT + "/nothing"))
    case("a link to itself", lambda: link(path))
    case("a folder", lambda: make(os.mkdir))
    case("a pipe", lambda: make(os.mkfifo))
    case("a device", lambda: link("/dev/zero"))
    case("not to be read", lambda: os.chmod(path, 0))
    case("one of the person before it", lambda: put(MINE + "/made.up.desktop", bad))
    case("one of the person with the same bytes", lambda: put(MINE + "/made.up.desktop", plain))
    case("hidden by the person", lambda: put(MINE + "/made.up.desktop", "[Desktop Entry]\nHidden=true\n"))
    case("what the link leads to is another one", lambda: append(other, "#\n"), before=lambda: link(other))
    case("in a folder of folders", lambda: None, yes, id="a-b-made", before=lambda: put(SYSTEM + "/a/b/made.desktop", plain))
    case("a name that leads out", lambda: None, id="../made.up")
    case("longer than may be", lambda: append(path, "#" * 300000))
    acts = entry(Actions="new;", more="\n[Desktop Action new]\nName=New\nExec=lighthouse --new\n\n[Desktop Action other]\nName=Other\nExec=harbour\n")
    case("one of its actions", lambda: None, (None, [(BIN + "/lighthouse", ["lighthouse", "--new"])]), before=lambda: put(path, acts), action="do:new")
    case("an action that it does not list", lambda: None, (NO_ACTION, []), before=lambda: put(path, acts), action="do:other")
    case("an action, and the file is another one", lambda: append(path, "#\n"), before=lambda: put(path, acts), action="do:new")
    case("its program is gone", lambda: os.rename(BIN + "/lighthouse", BIN + "/aside"), (FAILED, []))
    os.rename(BIN + "/aside", BIN + "/lighthouse")

    # Swapped as fast as somebody can, for a hundred times Enter.
    anew(**{"made.up": plain})
    digest = drawn(shelf, one)[2]["made.up"]["digest"]
    stop = threading.Event()

    def swap():
        while not stop.is_set():
            for file in (other, same):
                os.link(file, path + ".t")
                os.rename(path + ".t", path)
    busy = threading.Thread(target=swap)
    busy.start()
    # The two can run in step for a while, and then it is always the same file: it goes on until both were there.
    seen, end = [], time.monotonic() + 10
    while len(seen) < 100 or not (yes in seen and (CHANGED, []) in seen) and time.monotonic() < end:
        seen.append(start(shelf, one, "made.up", digest))
    stop.set()
    busy.join()
    t.ok("swapped all the time: it starts what was drawn or nothing", [got for got in seen if got not in (yes, (CHANGED, []))] == [], [got for got in seen if got not in (yes, (CHANGED, []))])
    t.ok("and both were there", yes in seen and (CHANGED, []) in seen, (len(seen), seen[0]))


def the_call(t, shelf, one, hypr):
    """Each word as it stands in the file, and a unit that has nothing of the daemon's."""
    run = r'''lighthouse "a b" "\\$HOME" $HOME ${HOME} %% %h "" ; $(id) ` '''.strip()
    anew(**{"org.made-up.a b": entry("100% $HOME", r'lighthouse "a  b" "\\$HOME" %i %c %k %U ";" "%%h" "$(id)"', Icon="lamp", Path="/tmp/apps", DBusActivatable="true"), "odd": entry("Odd", run)})
    _, _, cards = drawn(shelf, one)
    t.ok("a line with a field code that nobody knows is no application", list(cards) == ["org.made-up.a b"], cards)
    systemd.here.heard.clear()
    t.ok("it is started", start(shelf, one, "org.made-up.a b", cards["org.made-up.a b"]["digest"], value="token-1:2/3")[0] is None)
    name, mode, given = systemd.here.apps[0]
    t.ok("in a unit with its name", re.fullmatch(r"app-org\.made\\x2dup\.a\\x20b@[0-9a-f]{16}\.service", name) and mode == "fail", name)
    words = ["lighthouse", "a  b", "$HOME", "--icon", "lamp", "100% $HOME", SYSTEM + "/org.made-up.a b.desktop", ";", "%h", "$(id)"]
    t.ok("with these properties and no other", given == dict(unit("100% $HOME", BIN + "/lighthouse", words, "/tmp/apps", "token-1:2/3"), others=[]), given)
    t.ok("each of the type that systemd wants", systemd.here.types == TYPES, systemd.here.types)
    t.ok("systemd is listened to only meanwhile", t.until("it is told so", lambda: "Unsubscribe" in systemd.here.heard) and systemd.here.heard == ["Subscribe", "Unsubscribe"], systemd.here.heard)
    for odd in ("", "a b", "a\nPATH=/tmp", "x" * 257):
        start(shelf, one, "org.made-up.a b", cards["org.made-up.a b"]["digest"], value=odd)
        t.ok("what is no token does not go along", "Environment" not in systemd.here.apps[0][2], systemd.here.apps)
    uses = drawn(shelf, one)[0]["uses"]
    count = {u["entry"]: u["times"] for u in uses}
    t.ok("starts are counted by a digest alone, and the answer has their places", all(re.fullmatch("[0-9a-f]{32}", e) for e in count) and sorted(count.values()) == list(range(1, len(count) + 1))
         and {image.digest(b"made.up")[:32], image.digest(b"org.made-up.a b")[:32]} < set(count), uses)


def windows(t, shelf, one, hypr):
    """Enter on one that runs goes to its window, and to no other."""
    anew(lamp=entry("Lamp", StartupWMClass="Made-Lamp"), boat=entry("Boat"))
    hypr.has(("0xa1", "made-lamp"), ("0xb2", "boat"), ("0xc3", "someone.else"))
    cards = drawn(shelf, one)[2]
    before = drawn(shelf, one)[0]["uses"]
    hypr.steps.clear()
    t.ok("it goes there and starts nothing", start(shelf, one, "lamp", cards["lamp"]["digest"], "go", "0xa1") == (None, []) and len(hypr.steps) > 0 and all("0xa1" in s for s in hypr.steps), hypr.steps)
    t.ok("which is no start that counts", drawn(shelf, one)[0]["uses"] == before)
    hypr.steps.clear()
    for what, address in (("another application's", "0xb2"), ("nobody's", "0xc3"), ("one that is gone", "0xd4"), ("what is no window", '0xa1" })'), ("something longer", "a" * 5000)):
        t.ok(f"it does not go to {what}", start(shelf, one, "lamp", cards["lamp"]["digest"], "go", address) == (GONE, []) and hypr.steps == [], hypr.steps)
    t.ok("nor nowhere", start(shelf, one, "lamp", cards["lamp"]["digest"], "go", "")[0] == NO_ACTION)


def not_for_everybody(t, shelf, one, hypr):
    anew(lamp=entry("Lamp"))
    digest = drawn(shelf, one)[2]["lamp"]["digest"]
    whole = dict(plugin=one["plugin"], turn=one["turn"], name="lamp", digest=digest, action="start", value="")
    systemd.here.apps.clear()
    plain = t.Shelf(attach=False)
    t.ok("only the shelf starts anything", plain.refused("start", **whole) == allow.REFUSED and plain.refused("source_data", **whole) == allow.REFUSED)
    plain.close()
    for action in ("", "run", "do:", "Start", "paste"):
        t.ok(f"there is no {action!r}", shelf.refused("start", **dict(whole, action=action)) == NO_ACTION)
    t.ok("nor an action of nobody", shelf.refused("start", **dict(whole, action="do:new")) == NO_ACTION)
    for id in ("", "boat", "Lamp", "lamp.desktop", SYSTEM + "/lamp"):
        t.ok(f"nor an application {id!r}", shelf.refused("start", **dict(whole, name=id)) == CHANGED)
    emoji = next(s for s in shelf.ask("sources")["sources"] if s["name"] == "yobu/app.yobu.emoji")
    t.ok("nor does another plugin start one", shelf.refused("start", **dict(whole, plugin=emoji["plugin"], turn=emoji["turn"])) == "This plugin cannot do that.")
    shelf.ask("plugin_switch", plugin=one["plugin"], turn=one["turn"], active=False)
    off = allow.rows(shelf)["Applications"]
    t.ok("a key from before it was switched off does nothing", shelf.refused("start", **whole) == allow.CHANGED)
    t.ok("nor one after that", shelf.refused("start", **dict(whole, turn=off["turn"])) == "This plugin cannot do that.")
    shelf.ask("plugin_switch", plugin=off["plugin"], turn=off["turn"], active=True)
    on = allow.rows(shelf)["Applications"]
    t.ok("switched on again it needs no other yes, and systemd heard nothing", on["state"] == "on" and shelf.refused("start", **whole) == allow.CHANGED and systemd.here.apps == [], systemd.here.apps)
    return on


def one_at_a_time(t, shelf, one, hypr):
    anew(lamp=entry("Lamp"))
    whole = dict(plugin=one["plugin"], turn=one["turn"], name="lamp", digest=drawn(shelf, one)[2]["lamp"]["digest"], action="start", value="")
    systemd.here.apps.clear()
    systemd.here.job = ""
    shelf.s.sendall((json.dumps({"method": "start", "params": whole}) + "\n").encode())
    t.until("systemd is asked", lambda: systemd.here.apps)
    systemd.here.ended("app-other@1.service", "done")
    t.ok("others go on meanwhile", t.cli("status")[0] == 0)
    # The shelf that asked is gone before its answer.
    shelf.open()
    t.ok("another start does not come between", shelf.refused("start", **whole) == FAILED and len(systemd.here.apps) == 1, systemd.here.apps)
    systemd.here.ended(systemd.here.apps[0][0], "done")
    systemd.here.job = "done"
    t.until("until the first is done with", lambda: shelf.reply("start", **whole)["ok"])


def nosy(t, shelf, one, hypr):
    """A plugin of somebody else that looks for what it must not see, and that gives bad answers."""
    files = {f: open(f"/tmp/plugins/nosy/{f}", "rb").read() for f in os.listdir("/tmp/plugins/nosy")}
    folder = allow.put("nosy", files, t.HOME + "/.config/yobu/plugins")
    page, _ = allow.look(shelf, "folder/dev.sample.nosy")
    t.ok("it can be allowed like any other", page["look"] != 0 and "It sees the names, search words and kinds of your applications" in page["says"][0], page)
    two = allow.allow(shelf, page)
    shutil.rmtree(folder)

    def headings(name="Lamp", **more):
        anew(**{"marker-id": entry(name, "lighthouse marker-line", **dict({"Comment": "a marker in a note", "Icon": "marker-icon", "StartupWMClass": "marker-class", "Path": "/marker"}, **more)), "other": entry("Other")})
        got = shelf.reply("source_data", plugin=two["plugin"], turn=two["turn"])
        return got["error"] or [line.split("\t")[3] for line in shelf.f.read(got["data"]["size"]).decode().split("\n")[:-1]]
    hypr.has(("0xa1", "marker-class"))
    t.ok("its lines have its heading", headings() == ["Not seen", ""], headings())
    cards = drawn(shelf, two)[2]
    t.ok("it is not told ids, paths, lines, notes, pictures or windows, nor what is used", start(shelf, two, "marker-id", cards["marker-id"]["digest"])[0] is None and headings() == ["Not seen", ""])
    t.ok("but it looks: a keyword is one of its words", headings(Keywords="marker;") == ["Seen", ""], headings(Keywords="marker;"))
    t.ok("and the counts of each plugin are its own", len(drawn(shelf, two)[0]["uses"]) == 1 and image.digest(b"marker-id")[:32] not in [u["entry"] for u in drawn(shelf, one)[0]["uses"]])
    t.ok("what it leaves out is there all the same", headings("Do nothing with it") == ["Not seen", "-"], headings("Do nothing with it"))
    for name, why in (("Do it twice", BROKEN), ("Do call it Yobu", BROKEN)):
        t.ok(f"an answer counts whole or not at all: {name}", headings(name) == why, headings)
    r = allow.rows(shelf)["Nosy"]
    t.ok("twice is not yet too often", r["state"] == "on", r)
    t.ok("a number that nobody has ends it", headings("Do go too far") == "The plugin did not finish.")
    r = allow.rows(shelf)["Nosy"]
    t.ok("three times a day is", (r["state"], r["why"]) == ("off", "Switched off: it failed three times today."), r)
    shelf.ask("plugin_switch", plugin=r["plugin"], turn=r["turn"], active=True)
    two = allow.rows(shelf)["Nosy"]
    slow = threading.Timer(0.3, lambda: seen.append(t.cli("status")[0]))
    seen = []
    slow.start()
    # By its own limit of time to work, or by the daemon, whichever is first.
    said = headings("Do hang")
    t.ok("one that does not end is ended", said in ("The plugin took too long.", "The plugin did not finish.") and seen == [0], (said, seen))
    # Yobu's own copy is another file now, as if somebody had written into it.
    kept = t.HOME + "/.local/share/yobu/plugins"
    image_ = f"{kept}/{os.listdir(kept)[0]}/{allow.OWN_IMAGE}"
    os.chmod(image_, 0o600)
    with open(image_, "r+b") as f:
        f.seek(-1, 2)
        last = f.read(1)
        f.seek(-1, 2)
        f.write(bytes([last[0] ^ 1]))
    t.ok("only the file that was allowed runs", headings() == "The plugin's file is not the one that was allowed.")
    shelf.ask("plugin_remove", plugin=two["plugin"], turn=two["turn"])


def links(t, shelf, one, hypr):
    """The shelf's links open the way an application starts. Everybody else gets the address and opens it himself."""
    address = "https://page.test/quay?a=$HOME&b=%25"
    t.copy(address)
    clip = t.until("a link is copied", lambda: shelf.items("quay"))[0]
    systemd.here.apps.clear()
    plain = t.Shelf(attach=False)
    t.ok("a command gets the address", plain.act(clip["id"], "open", value="start")["url"] == address and systemd.here.apps == [])
    plain.close()
    got = shelf.act(clip["id"], "open", value="start")
    name, _, given = systemd.here.apps[0]
    t.ok("the shelf has it opened", got == {"action": "open", "activated": int(clip["id"])} and given["ExecStartEx"] == [(BIN + "/xdg-open", ["xdg-open", address], ["no-env-expand"])] and "Environment" not in given, (got, given))
    t.ok("and the address stands in no name", given["Description"] == "Link opened from Yobu" and name.startswith("app-xdg\\x2dopen@"), (name, given))
    systemd.here.job = "failed"
    t.ok("a browser that does not come is told", shelf.refused("action", id=clip["id"], action="open", value="start") == "Couldn’t open this link.")
    shelf.act(clip["id"], "delete")


def about(t, shelf, one, hypr):
    """The page About of the settings: the shelf names a row, and the daemon alone knows what is copied and opened."""
    systemd.here.apps.clear()
    for row, address in (("help", "/blob/main/docs/TROUBLESHOOTING.md"), ("report", "/issues/new?template=problem.yml"), ("source", ""), ("licenses", "/blob/main/THIRD_PARTY_NOTICES.md")):
        shelf.ask("about", action="open", name=row, value="token-7")
        given = systemd.here.apps[-1][2]
        t.ok("the row " + row, given["ExecStartEx"][0][1] == ["xdg-open", "https://github.com/oae/yobu" + address] and "XDG_ACTIVATION_TOKEN=token-7" in given["Environment"], given)
    shelf.ask("about", action="open", name="notes")
    t.ok("what is new is told at this version's release", re.fullmatch(r"https://github\.com/oae/yobu/releases/tag/(v\d+\.\d+\.\d+|nightly)", systemd.here.apps[-1][2]["ExecStartEx"][0][1][1]), systemd.here.apps[-1])
    shelf.ask("about", action="open", name="sponsor")
    t.ok("and the one for the sponsors", systemd.here.apps[-1][2]["ExecStartEx"][0][1] == ["xdg-open", "https://github.com/sponsors/oae"], systemd.here.apps[-1])
    n = len(systemd.here.apps)
    for wrong in ({}, {"action": "open"}, {"action": "open", "name": "https://page.test"}, {"action": "open", "name": "../x"}, {"action": "run", "name": "help"}):
        t.ok(f"nothing else is opened: {wrong}", shelf.refused("about", **wrong) == "Yobu has no such page." and len(systemd.here.apps) == n)
    shelf.ask("about", action="copy", value="made up by the shelf", name="help")
    version = subprocess.run([t.BIN + "/yobu", "--version"], capture_output=True, text=True).stdout.strip()
    number, nightly, build, day = re.fullmatch(r"yobu (\S+)(?: \((nightly )?(\S+), (.+)\))?", version).groups()
    line = t.pasted().decode()
    t.ok("the copied line says which Yobu this is", re.fullmatch(r"Yobu " + re.escape(number) + (" nightly" if nightly else "") + r" on \S.{0,59}" + (re.escape(f" · Build {build} · {day}") if build else ""), line), (line, version))


def no_second_way(t, shelf, one, hypr):
    """When systemd does not start it nobody does. `Unsubscribe` is asked for each time, too."""
    anew(lamp=entry("Lamp"))
    digest = drawn(shelf, one)[2]["lamp"]["digest"]
    before = drawn(shelf, one)[0]["uses"]
    for what, job in (("systemd says no", False), ("its program does not start", "failed"), ("it is not waited for", "canceled")):
        systemd.here.job = job
        got = start(shelf, one, "lamp", digest)
        t.ok(f"when {what} that is said", got[0] == FAILED and len(got[1]) == 1, got)
    for what, job, want in (("does not even answer", None, FAILED), ("says no more once it has it", "", None)):
        systemd.here.job, began = job, time.monotonic()
        got = start(shelf, one, "lamp", digest)
        t.ok(f"when systemd {what} nobody waits for ever", got[0] == want and 2.5 < time.monotonic() - began < 5, (got, time.monotonic() - began))
    systemd.here.leave()
    systemd.here.apps.clear()
    got = shelf.refused("start", plugin=one["plugin"], turn=one["turn"], name="lamp", digest=digest, action="start", value="")
    t.ok("without systemd nothing starts", got == FAILED, got)
    t.ok("and none of it counts", drawn(shelf, one)[0]["uses"] == before)
    systemd.here = None


def measure(t, shelf, facts, idle, many=160):
    """What it costs with so many made-up applications: reading them, starting one, and waiting."""
    kinds = ["Game", "Network;WebBrowser", "Graphics", "AudioVideo;Audio", "Office", "Utility", "Development;IDE", ""]
    lines = "".join(f"Name[{x}]=Made up in {x}\nComment[{x}]=What it is, in {x}\n" for x in ("de", "es", "fr", "it", "ja", "ko", "pl", "pt_BR", "ru", "tr", "uk", "zh_CN"))
    anew(**{f"org.made.App{n}": entry(f"Application {n:03}", more=lines, GenericName="A made-up application", Comment="It does nothing", Keywords="one;two;three;", Categories=kinds[n % 8] + ";", Icon=f"org.made.App{n}") for n in range(many)})
    r = allow.rows(shelf)["Applications"]
    one = allow.allow(shelf, allow.look(shelf, NAME)[0]) if r["state"] == "ask" else r
    hypr = Hyprland(t)
    hypr.has(("0xa1", "org.made.app1"), ("0xb2", "someone.else"))
    got, lines, cards = drawn(shelf, one)
    t.ok("all of them are there", len(lines) == many, len(lines))

    def show(what, times, goal):
        times.sort()
        print(f"{what}: median {statistics.median(times):.1f} ms, p95 {times[int(len(times) * 0.95)]:.1f} ms, goal {goal} ms ({len(times)} times)")
    asked = []
    line = json.dumps({"method": "source_data", "params": {"plugin": one["plugin"], "turn": one["turn"]}}).encode() + b"\n"
    for _ in range(100):
        began = time.perf_counter()
        shelf.s.sendall(line)
        head = shelf.f.readline()
        asked.append((time.perf_counter() - began) * 1000)
        shelf.f.read(json.loads(head)["data"]["size"])
    show(f"{many} applications, asked to answered", asked, 12)
    starts = []
    for _ in range(100):
        began = time.perf_counter()
        shelf.ask("start", plugin=one["plugin"], turn=one["turn"], name="org.made.App7", digest=cards["org.made.App7"]["digest"], action="start", value="")
        starts.append((systemd.here.at - began) * 1000)
    show("start, from the shelf to systemd, with the bus and this script's own part", starts, 1)
    shelf.close()
    hypr.s.close()
    time.sleep(3)
    print(f"wake-ups in 20 s of doing nothing, Applications on: {idle()}")
    print("memory with Applications on and used:", facts())
