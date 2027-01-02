"""Yobu installs a newer version of itself: from a made-up GitHub on this sandbox's own network, with a made-up key. The programs are the built
ones; only the key that they know, and in the new one the number of its build, are other ones. `t` is e2e.py."""
import http.server, os, shlex, shutil, ssl, subprocess, sys, threading, time
import systemd

HOME, LOG = "/tmp/house", "/tmp/daemon.log"
MINE = HOME + "/.local/bin/yobu"
PACK = f"yobu-linux-{os.uname().machine}"
NEW = "0d15ea5e"
# Stands for `systemctl`: a restart ends the daemon that is there and starts the one that is installed now, as the unit would.
CTL = f"""#!/bin/sh
echo "$*" >>/tmp/systemctl.log
case "$*" in
*NRestarts*) cat /tmp/restarts ;;
*restart*)
    kill "$(cat /tmp/daemon.pid)"; while kill -0 "$(cat /tmp/daemon.pid)" 2>/dev/null; do sleep 0.02; done
    {MINE} daemon 2>>{LOG} & echo $! >/tmp/daemon.pid
    sleep 0.3; if kill -0 $! 2>/dev/null; then echo 0; else echo 9; fi >/tmp/restarts ;;
esac
"""


class Github:
    """What github.com and the place of its files answer, and what they were asked for."""

    def __init__(self):
        self.files, self.asked, self.seen = {}, [], []
        here = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                host = self.headers["Host"]
                here.asked.append(host + self.path)
                here.seen.append(dict(self.headers))
                body = here.files.get(self.path.split("/releases", 1)[-1] if host == "github.com" else self.path.split("?")[0])
                if body is not None and host == "github.com" and "/download/" in self.path:
                    # As GitHub does it: the file lies at another address, for a while, and that is longer than some of the files.
                    here.files["/made-up/1"] = body
                    self.send_response(302)
                    self.send_header("Location", "https://release-assets.githubusercontent.com/made-up/1?sig=" + "made%2Bup" * 100)
                    self.send_header("Content-Length", "0")
                    return self.end_headers()
                self.send_response(200 if body is not None else 404)
                self.send_header("Content-Length", str(len(body or b"")))
                self.end_headers()
                try:
                    self.wfile.write(body or b"")
                except OSError:
                    pass

            def log_message(self, *_):
                pass

        self.server = http.server.ThreadingHTTPServer(("93.184.216.34", 443), Handler)
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain("/tmp/work/cert.pem", "/tmp/work/key.pem")
        self.server.socket = context.wrap_socket(self.server.socket, server_side=True)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def close(self):
        self.server.shutdown()
        self.server.server_close()

    def packs(self):
        return [a for a in self.asked if a.endswith(".tar.gz")]


def test(t):
    # "yobu 0.3.0 (88c0c997, 31 December 2026)". A newer one may have the same number.
    says = subprocess.run([t.YOBU, "--version"], capture_output=True, text=True).stdout
    V, before = says.split()[1], says.split("(")[-1].split(",")[0].split()[-1]
    D = f"/download/v{V}/"
    key = subprocess.run("openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -outform DER | base64 -w0", shell=True, capture_output=True, text=True).stdout
    other = subprocess.run("openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -outform DER | base64 -w0", shell=True, capture_output=True, text=True).stdout
    point = lambda k: subprocess.run(f"echo {k} | base64 -d | openssl pkey -inform DER -pubout -outform DER | tail -c 65 | od -An -v -tx1 | tr -d ' \\n'", shell=True, capture_output=True, text=True).stdout
    text = open("/tmp/repo/pkg/base/updates.blood").read()
    known = {track: text.split(f'{track.upper()}_KEY: str = "')[1][:130] for track in ("stable", "nightly")}

    def programs(folder, build):
        """The five, with the test's keys and this build."""
        shutil.copytree(t.BIN, folder, symlinks=True, ignore=lambda d, names: [n for n in names if d == t.BIN and not (n.startswith("yobu") and "." not in n or n == "plugins")])
        data = open(folder + "/yobu", "rb").read()
        t.ok("the program has both keys", all(data.count(k.encode()) for k in known.values()))
        data = data.replace(known["stable"].encode(), point(key).encode()).replace(known["nightly"].encode(), point(other).encode()).replace(before[:8].encode(), build.encode())
        open(folder + "/yobu", "wb").write(data)

    def pack(build, change=lambda top: None):
        """The archive of a release, as scripts/release.sh packs it."""
        shutil.rmtree("/tmp/pack", ignore_errors=True)
        top = f"/tmp/pack/{PACK}"
        os.makedirs(top)
        programs(top + "/build", build)
        for n in ["assets", "systemd", "config.default.toml", "install.sh", "uninstall.sh"]:
            (shutil.copytree if os.path.isdir("/tmp/repo/" + n) else shutil.copy)("/tmp/repo/" + n, top + "/" + n)
        change(top)
        subprocess.run(["tar", "-C", "/tmp/pack", "-czf", f"/tmp/pack/{PACK}.tar.gz", PACK], check=True)
        return open(f"/tmp/pack/{PACK}.tar.gz", "rb").read()

    def release(track="stable", tag="v" + V, build=NEW, version=None, with_key=None, when=None, signed=True):
        """Puts what lies in /tmp/pack on the made-up GitHub."""
        k = with_key or {"stable": key, "nightly": other}[track]
        r = subprocess.run([sys.executable, "-I", "/tmp/repo/scripts/update-list.py", track, version or tag[1:], build, "2 January 2027", str(when or int(time.time()) + 86400), point(k), f"/tmp/pack/{PACK}.tar.gz"], input=k, capture_output=True, text=True)
        t.ok("a release is signed", r.returncode == 0, r.stderr)
        web.files = {".atom": f"<feed><link href='https://github.com/oae/yobu/releases/tag/{tag}'/><link href='https://github.com/oae/yobu/releases/tag/v0.0.1'/></feed>".encode()}
        for n in ["yobu-update.json"] + (["yobu-update.json.sig"] if signed else []) + [PACK + ".tar.gz"]:
            web.files[f"/download/{tag}/{n}"] = open("/tmp/pack/" + n, "rb").read()

    # A house where somebody has installed Yobu by its own installer.
    os.makedirs("/tmp/stub")
    open("/tmp/stub/systemctl", "w").write(CTL)
    os.chmod("/tmp/stub/systemctl", 0o755)
    open("/tmp/restarts", "w").write("0")
    env = {**os.environ, "HOME": HOME, "PATH": "/tmp/stub:/usr/bin", "MALLOC_TRIM_THRESHOLD_": "131072", "BLOOD_THREADS": "2", "XDG_DATA_DIRS": "/tmp/nothing"}
    # Somebody's home is a link to another disk. The system names the program by where it really is.
    os.mkdir("/tmp/other-disk")
    os.symlink("/tmp/other-disk", HOME)
    for folder in ["/.config/hypr", "/.local/lib/yobu/plugins"]:
        os.makedirs(HOME + folder)
    os.makedirs("/tmp/first")
    pack(before[:8])
    made = subprocess.run(["sh", f"/tmp/pack/{PACK}/install.sh", "update", "/tmp/first"], env=env, capture_output=True, text=True)
    t.ok("the first one is there", made.returncode == 0 and os.path.exists(MINE), made)
    r = subprocess.Popen([MINE, "daemon"], env=env, stderr=open(LOG, "a"))
    threading.Thread(target=r.wait, daemon=True).start()
    open("/tmp/daemon.pid", "w").write(str(r.pid))
    at_home = lambda *a: subprocess.run([MINE, *a], env=env, capture_output=True, text=True)
    t.until("its daemon answers", lambda: at_home("status").returncode == 0)
    t.until("its history is on the disk", lambda: not t.json.loads(at_home("status").stdout)["memoryOnly"], 15)
    if systemd.here:
        systemd.here.leave()
        systemd.here = None
    jobs, usual = [], systemd.Systemd.app

    def app(self, name, mode, properties, types):
        if not name.startswith("yobu-update-"):
            return usual(self, name, mode, properties, types)
        path, words, _ = properties["ExecStartEx"][0]
        jobs.append(subprocess.Popen(words, executable=path, env=env, stdout=open(LOG, "a"), stderr=subprocess.STDOUT))
        return "done"

    start = systemd.Systemd.start

    def start_at_home(self, name, mode, properties, fd):
        was = os.environ["HOME"]
        if name.startswith("yobu-link-"):
            path, words, _ = properties["ExecStart"][0]
            self.links.append((name, mode, properties))
            self.linked.append(subprocess.Popen(words, executable=path, stdin=fd, env={"PATH": "/usr/bin", "HOME": HOME}))
            os.close(fd)
            return True
        return start(self, name, mode, properties, fd)
    systemd.Systemd.app, systemd.Systemd.start = app, start_at_home
    try:
        shelf = t.Shelf()
        look = lambda: shelf.ask("update", action="look")

        def comes(what, state, fault="", seconds=20):
            got = t.until(what, lambda: (x := look()) and x["state"] not in ("asking", "fetching") and x, seconds)
            t.ok(what + ": " + state + fault, (got["state"], got.get("fault", "")) == (state, fault), got)
            return got

        def check(what, state, fault=""):
            shelf.ask("update", action="check")
            return comes(what, state, fault)
        first = look()
        if hasattr(t.page, "server"):
            t.page.server.shutdown()
            t.page.server.server_close()
        t.ok("nothing was asked by itself, and the one question is open", first["state"] == "" and first["way"] == "self" and first["asks"] and not systemd.here.links, first)
        check("without a network", "fault", "offline")
        web = Github()
        web.files = {}
        check("a GitHub that has nothing of it", "fault", "strange")
        pack(NEW)
        release(signed=False)
        t.ok("one that is not signed yet is none", "label" not in check("no signed release", "current"))
        release(with_key=other)
        t.ok("nor one with another key", "label" not in check("the key of the other track", "fault", "unsigned"))
        release()
        web.files[D + "yobu-update.json"] = web.files[D + "yobu-update.json"].replace(V.encode(), b"9.9.8")
        check("a list that was changed", "fault", "unsigned")
        release(version="9.9.8")
        check("one that lies at the address of another", "fault", "strange")
        release(when=1000)
        check("an older commit", "current")
        release(tag="v0.0.2")
        check("a lower number", "current")
        t.ok("no file was fetched so far", web.packs() == [], web.asked)

        release()
        found = check("a newer one", "offer")
        t.ok("it is offered, and not fetched", found["label"] == V and found["tag"] == "v" + V and found["checked"] > 0 and web.packs() == [], (found, web.asked))
        t.ok("the shelf has a dot", "update" in shelf.events or shelf.event("update") is None)
        shelf.ask("update", action="seen")
        t.ok("GitHub is asked for the same as by everybody", all(h.get("User-Agent") == "Yobu" and not {"Cookie", "Authorization", "Referer"} & h.keys() for h in web.seen), web.seen[-1])

        # Another file than the signed one, or half of it.
        good = web.files[D + PACK + ".tar.gz"]
        for what, bad in [("another file", good[:-1] + b"x"), ("a longer one", good + b"x"), ("a shorter one", good[:1000])]:
            web.files[D + PACK + ".tar.gz"] = bad
            shelf.ask("update", action="get")
            got = comes(what, "fault", "strange" if what == "a longer one" else "unsigned")
            check("it is offered again", "offer")
        t.ok("nothing was installed", jobs == [] and at_home("--version").stdout == says)
        web.files[D + PACK + ".tar.gz"] = good

        # One that does not start: the one before it comes back.
        def lame(top):
            says = subprocess.run([top + "/build/yobu", "--version"], capture_output=True, text=True).stdout.strip()
            open(top + "/build/yobu", "w").write(f"#!/bin/sh\n[ \"$1\" = --version ] && echo '{says}' && exit\nexit 1\n")
            os.makedirs(top + "/build/plugins/late")
            open(top + "/build/plugins/late/plugin.json", "w").write("{}")
        pack("bad0bad0", lame)
        release(build="bad0bad0")
        check("one that will not start", "offer")
        t.copy("a lantern on the pier")
        t.until("a clip is there", lambda: shelf.items("lantern"))
        old = {f: open(f, "rb").read() for d, _, names in os.walk(HOME + "/.local/lib") for f in [d + "/" + n for n in names]}
        t.EXPECTED.append(("yobu: The new version did not start.", 1))
        t.EXPECTED.append(("yobu: the update did not start, and the version before it is back", 1))
        began = time.monotonic()
        shelf.ask("update", action="get")
        t.until("it is installed", lambda: jobs, 20)
        shelf.close()
        t.ok("the program for it says that it went wrong", jobs.pop().wait(30) == 1)
        t.until("the daemon is back", lambda: at_home("status").returncode == 0)
        t.ok("it is the one before, without a long wait", t.json.loads(at_home("status").stdout)["build"][:8] == before[:8] and time.monotonic() - began < 15, time.monotonic() - began)
        t.ok("all its files are as they were", {f: open(f, "rb").read() for f in old} == old)
        shelf = t.Shelf()
        got = look()
        t.ok("the page says so", (got["state"], got["fault"]) == ("fault", "broken"), got)

        # One that hangs, and the computer goes off while it is waited for. At the next sign-in the one before it is back.
        def hangs(top):
            says = subprocess.run([top + "/build/yobu", "--version"], capture_output=True, text=True).stdout.strip()
            open(top + "/build/yobu", "w").write(f"#!/bin/sh\n[ \"$1\" = --version ] && echo '{says}' && exit\nexec sleep 1000\n")
        pack("bad1bad1", hangs)
        release(build="bad1bad1")
        check("one that will hang", "offer")
        shelf.ask("update", action="get")
        t.until("that is installed", lambda: jobs, 20)
        shelf.close()
        mend, units = HOME + "/.config/systemd/user/yobu-mend.service", HOME + "/.config/systemd/user/graphical-session.target.wants/yobu-mend.service"
        t.until("it is there instead", lambda: open(MINE, "rb").read(9) == b"#!/bin/sh" and os.path.exists("/proc/" + open("/tmp/daemon.pid").read().strip() + "/exe") and b"sleep" in open("/proc/" + open("/tmp/daemon.pid").read().strip() + "/cmdline", "rb").read())
        last = jobs.pop()
        last.kill()
        last.wait()
        os.kill(int(open("/tmp/daemon.pid").read()), 9)
        t.ok("a unit waits for the next sign-in", os.path.samefile(mend, units))
        unit = open(mend).read()
        words = shlex.split(unit.split("ExecStart=")[1].splitlines()[0])
        t.ok("it has something to do", os.path.exists(unit.split("ConditionPathExists=")[1].splitlines()[0]), unit)
        r = subprocess.run(words, env=env, capture_output=True, text=True)
        t.ok("it puts all of them back", r.returncode == 0 and {f: open(f, "rb").read() for f in old} == old, r)
        t.ok("and has gone", not os.path.lexists(mend) and not os.path.lexists(units))
        again = lambda: open("/tmp/daemon.pid", "w").write(str((p := subprocess.Popen([MINE, "daemon"], env=env, stderr=open(LOG, "a"))).pid)) and threading.Thread(target=p.wait, daemon=True).start()
        t.EXPECTED[-1] = (t.EXPECTED[-1][0], 2)
        again()
        t.until("it runs again", lambda: at_home("status").returncode == 0)
        shelf = t.Shelf()
        got = look()
        t.ok("the page says that it did not start", (got["state"], got["fault"]) == ("fault", "broken"), got)
        shelf.close()
        state = HOME + "/.local/state/yobu/updates.json"
        kept = t.json.loads(open(state).read())
        t.ok("and which one that was", kept["broken"] == "bad1bad1" and kept["going"] == "", kept)

        # And one that does. What was found before is an old story by now, and GitHub has another one in its place.
        os.kill(int(open("/tmp/daemon.pid").read()), 15)
        time.sleep(0.5)
        kept["checked"] = 1000
        open(state, "w").write(t.json.dumps(kept))
        pack(NEW)
        release()
        again()
        t.until("it runs once more", lambda: at_home("status").returncode == 0)
        t.until("with its history", lambda: not t.json.loads(at_home("status").stdout)["memoryOnly"], 15)
        shelf = t.Shelf()
        t.ok("the old offer stands there", look()["state"] == "offer", look())
        before_it = len(web.packs())
        shelf.ask("update", action="get")
        t.until("the next one is installed", lambda: jobs, 20)
        shelf.close()
        t.ok("the program for it ends well", jobs.pop().wait(30) == 0, open(LOG).read())
        status = t.json.loads(at_home("status").stdout)
        t.ok("no unit is left that would bring the old one back", not os.path.lexists(mend))
        t.ok("the new daemon answers", status["build"][:8] == NEW and len(web.packs()) == before_it + 1, status)
        t.ok("the file was not kept", os.listdir(HOME + "/.local/state/yobu/update") == ["started"], os.listdir(HOME + "/.local/state/yobu/update"))
        t.until("it opens the same history", lambda: not t.json.loads(at_home("status").stdout)["memoryOnly"], 15)
        # The shelf was open when it was asked for.
        shelf = t.Shelf(end=systemd.here.channel())
        seen = []
        while "settings" not in seen:
            seen.append((got := shelf.line())["event"])
        t.ok("and comes back at the page About", got["source"] == "about", got)
        t.ok("the clips stayed", shelf.items("lantern"))
        t.until("what was on the clipboard is there again", lambda: t.pasted() == b"a lantern on the pier")
        t.ok("it is the newest", check("the same release again", "current").get("label") is None)

        # The other track, and by itself.
        pack("feedface")
        release("nightly", "nightly", "feedface", V)
        t.settle(shelf, lambda c: c["updates"].update(track="nightly"))
        t.ok("another track is not asked about by itself", look()["state"] == "" and not look()["asks"] is None)
        n = len(web.packs())
        t.settle(shelf, lambda c: c["updates"].update(automatic=True))
        got = comes("the nightly one is fetched as soon as that is switched on", "ready")
        t.ok("it waits while the shelf is open", got["label"] == V + " nightly" and len(web.packs()) == n + 1 and jobs == [], got)
        t.ok("without a dot, as nobody has to do anything", not look()["asks"])
        shelf.close()
        # Nothing happens for ten seconds, and it is installed.
        t.until("it is installed once nobody uses Yobu", lambda: jobs, 30)
        t.ok("the program for it ends well, too", jobs.pop().wait(30) == 0, open(LOG).read())
        t.ok("this is the nightly one", t.json.loads(at_home("status").stdout)["build"][:8] == "feedface")
        web.close()
    finally:
        systemd.Systemd.app, systemd.Systemd.start = usual, start
        if systemd.here:
            systemd.here.leave()
            systemd.here = None
        pid = int(open("/tmp/daemon.pid").read())
        os.kill(pid, 15)
    t.until("its daemon ends", lambda: not os.path.exists(f"/proc/{pid}") or open(f"/proc/{pid}/stat").read().rsplit(")", 1)[1].split()[0] == "Z")
    t.copy("something else")
