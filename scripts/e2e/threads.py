"""Threads of T3 Code from its port to the shelf, with the real programs and a made-up T3 Code: it answers as the real one does, in the
same words. `t` is e2e.py with its helpers. The browser of the person is this script."""
import base64, collections, hashlib, http.server, json, os, re, shutil, socket, subprocess, threading, time, urllib.error, urllib.parse, urllib.request
import allow, apps, image, systemd

NAME, PORT = "yobu/app.yobu.t3-threads", 3773
AT, READ, FULL = f"http://127.0.0.1:{PORT}", "orchestration:read", "orchestration:read orchestration:operate"
ALL = FULL + " settings:write source-control:write"
NOW = int(time.time())
QUESTION = {"requestId": "req-1", "questions": [{"id": "q1", "header": "Colour", "question": "Which colour\nshould the buoy have?", "multiSelect": False, "required": True, "allowCustomAnswer": True,
            "options": [{"label": "Red", "description": "As before", "value": "red"}, {"label": "Green"}]}]}


def thread(id, title, status="completed", project="p1", ago=60, settled=False, waits=False, **more):
    return {"threadId": id, "title": title, "projectId": project, "status": status, "latestRunId": "r", "waitingForInput": waits, "model": "made-up-1", "pinned": False, "settled": settled,
            "updatedAt": time.strftime("%Y-%m-%dT%H:%M:%S.000Z", time.gmtime(NOW - ago)), "link": f"https://app.t3.codes/threads/env-1/{id}", **more}


# Has the port of T3 Code and hands everything on. This script has a right that others do not have, so nobody can see that the port is its.
DOOR = """
import socket, sys, threading
def pour(a, b):
    try:
        while got := a.recv(65536):
            b.sendall(got)
    except OSError:
        pass
    for s in (a, b):
        try:
            s.shutdown(2)
        except OSError:
            pass
ear = socket.create_server(("127.0.0.1", int(sys.argv[1])))
while True:
    a = ear.accept()[0]
    b = socket.create_connection(("127.0.0.1", int(sys.argv[2])))
    for pair in ((a, b), (b, a)):
        threading.Thread(target=pour, args=pair, daemon=True).start()
"""


class T3:
    """`calls` has every tool that was asked for, `tokens` those that count."""

    def __init__(self):
        self.threads, self.projects = [], {"p1": "harbour", "p2": "lighthouse"}
        self.calls, self.tokens, self.codes, self.clients, self.revoked, self.sessions = [], {}, {}, {}, [], set()
        self.asks, self.words, self.lock = {}, {}, threading.Lock()
        # So long the threads that nobody works on any more take, and a sign-in after the page.
        self.late, self.slow = 0, 0
        # It ends the connection when it is asked for those threads, gives no sign-in back, and what its door runs, which is who listens.
        self.cut, self.refuses, self.runs = False, False, DOOR
        # The answers it has, by their question; the threads whose agent may do all that the person can; and what it does with an answer:
        # it takes it and ends the connection ("deaf"), or says nothing for so many seconds; says that number instead ("status"), or that
        # code ("refusal"); or sends a byte now and then ("drips"). "blind": so many threads cannot be asked for their questions.
        self.given, self.free, self.deaf, self.slow_answer = {}, set(), False, 0
        self.status, self.refusal, self.drips, self.blind = None, None, False, False
        # So many seconds it takes to end with the answer for one thread, and to say what is asked.
        self.takes, self.slow_read = {}, 0
        outer = self

        class Page(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"
            # A connection on which nobody asks anything is closed soon.
            timeout = 0.4

            def log_message(self, *_):
                pass

            def say(self, status, what, **headers):
                body = b"" if what is None else json.dumps(what).encode()
                self.send_response(status)
                for k, v in {"Content-Type": "application/json", **{k.replace("_", "-"): v for k, v in headers.items()}}.items():
                    self.send_header(k, v)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def do_GET(self):
                if self.path == "/.well-known/oauth-authorization-server":
                    return self.say(200, {"issuer": outer.at, **{k: outer.at + "/oauth/mcp/" + v for k, v in {"authorization_endpoint": "authorize", "registration_endpoint": "register", "token_endpoint": "token", "revocation_endpoint": "revoke"}.items()}})
                self.say(404, {})

            def do_POST(self):
                body = self.rfile.read(int(self.headers["Content-Length"])).decode()
                time.sleep(outer.late if '"settled":true' in body else outer.slow if self.path.endswith("/token") else 0)
                if outer.cut and '"settled":true' in body:
                    self.close_connection = True
                    return
                sends = '"action":"respond"' in body
                time.sleep(outer.slow_answer if sends else outer.slow_read if '"action":"read"' in body else 0)
                with outer.lock:
                    status, what, *more = outer.answer(self.path, body, self.headers)
                time.sleep(next((s for n, s in outer.takes.items() if sends and json.dumps(n) in body), 0))
                if sends and outer.deaf:
                    self.close_connection = True
                    return
                if sends and outer.drips:
                    outer.drips = False
                    self.send_response(200)
                    self.send_header("Content-Length", "1000")
                    self.end_headers()
                    try:
                        while True:
                            self.wfile.write(b" ")
                            time.sleep(1)
                    except OSError:
                        return
                self.say(status, what, **(more[0] if more else {}))

        class Server(http.server.ThreadingHTTPServer):
            def handle_error(self, *_):
                pass
        self.at = AT
        self.web = Server(("127.0.0.1", 0), Page)
        threading.Thread(target=self.web.serve_forever, args=(0.02,), daemon=True).start()
        self.start()

    def start(self):
        self.door = subprocess.Popen(["python3", "-I", "-c", self.runs, str(PORT), str(self.web.server_port)])
        while True:
            try:
                return urllib.request.urlopen(AT + "/.well-known/oauth-authorization-server").close()
            except OSError:
                time.sleep(0.01)

    def end(self):
        self.door.kill()
        self.door.wait()

    def answer(self, path, body, headers):
        if path == "/mcp":
            return self.mcp(json.loads(body), headers)
        if path.endswith("/register"):
            asked = json.loads(body)
            self.clients["client-1"] = asked
            return 201, {"client_id": "client-1", **asked}
        form = dict(urllib.parse.parse_qsl(body))
        if path.endswith("/token"):
            scope, asked = self.codes.pop(form["code"])
            proof = base64.urlsafe_b64encode(hashlib.sha256(form["code_verifier"].encode()).digest()).rstrip(b"=").decode()
            if proof != asked["code_challenge"] or form["redirect_uri"] != asked["redirect_uri"] or form["resource"] != self.at + "/mcp":
                return 400, {"error": "invalid_grant"}
            token = f"made-up-sign-in-{len(self.tokens) + len(self.revoked)}"
            self.tokens[token] = scope
            return 200, {"access_token": token, "token_type": "Bearer", "expires_in": 2592000, "scope": scope}
        if path.endswith("/revoke"):
            if self.refuses:
                return 400, {"error": "invalid_request"}
            self.tokens.pop(form["token"], None)
            self.revoked.append(form["token"])
            return 200, {}
        return 404, {}

    def mcp(self, asked, headers):
        if headers.get("Authorization", "")[7:] not in self.tokens:
            return 401, {"error": "invalid_token"}
        if asked["method"] == "initialize":
            name = f"session-{len(self.sessions)}"
            self.sessions.add(name)
            return 200, {"jsonrpc": "2.0", "id": asked["id"], "result": {"protocolVersion": "2025-06-18", "capabilities": {}}}, {"Mcp_Session_Id": name}
        if headers.get("Mcp-Session-Id") not in self.sessions:
            return 404, {}
        if "id" not in asked:
            return 202, None
        name, args = asked["params"]["name"], asked["params"]["arguments"]
        self.calls.append((name, args))
        if self.status and args.get("action") == "respond":
            return self.status, {}
        if self.blind and name == "t3_pending_request":
            return 500, {}
        got = self.respond(args, self.tokens[headers["Authorization"][7:]]) if args.get("action") == "respond" else self.tool(name, args)
        if isinstance(got, str):
            return 200, {"jsonrpc": "2.0", "id": asked["id"], "result": {"isError": True, "content": [{"type": "text", "text": json.dumps({"_tag": "McpToolError", "code": got, "message": "Made up."})}]}}
        return 200, {"jsonrpc": "2.0", "id": asked["id"], "result": {"isError": got is None, "structuredContent": got or {}, "content": []}}

    def respond(self, args, scope):
        q = self.asks.get(args["threadId"])
        if "operate" not in scope:
            return "capability_denied"
        if not q or q["requestId"] != args["requestId"]:
            return "invalid_request"
        if self.refusal:
            return self.refusal
        if args["threadId"] in self.free and scope != ALL:
            return "runtime_mode_escalation_denied"
        self.given[args["requestId"]] = args["answers"]
        del self.asks[args["threadId"]]
        next(x for x in self.threads if x["threadId"] == args["threadId"])["waitingForInput"] = False
        return {"requestId": args["requestId"], "status": "resolved"}

    def tool(self, name, args):
        def page(key, rows):
            at = args.get("cursor", 0)
            return {key: rows[at:at + args["limit"]], "nextCursor": at + args["limit"] if len(rows) > at + args["limit"] else None}
        if name == "t3_project_list":
            return page("projects", [{"id": k, "title": v} for k, v in self.projects.items()])
        if name == "t3_thread_list":
            return page("threads", [{k: v for k, v in one.items() if k != "settled"} for one in self.threads if one["settled"] == args["settled"]])
        if name == "t3_thread_search":
            return {"matches": [{**one, "source": "message" if args["query"] in self.words.get(one["threadId"], "") else "title", "snippet": self.words.get(one["threadId"], one["title"])}
                                for one in self.threads if args["query"] in one["title"] or args["query"] in self.words.get(one["threadId"], "")]} if self.words is not None else None
        if name == "t3_pending_request" and args["action"] in ("list", "read"):
            q = self.asks.get(args["threadId"])
            if args["action"] == "read" and (not q or args["requestId"] != q["requestId"]):
                return "invalid_request"
            return {"requestIds": [q["requestId"]] if q else []} if args["action"] == "list" else q


def page_of(shelf, one, had="", open=True):
    got, body = allow.data_of(shelf, one, digest=had, active=open)
    lines = [line.split("\t") for line in body.decode().split("\n")[:-1]]
    return got["threads"], lines, got.get("digest", "")


def comes(t, what, shelf, one, test):
    """Waits until the shelf is told of what `test` looks for, and asks as the shelf does: again after each event."""
    end = time.monotonic() + 8
    while True:
        page, lines, digest = page_of(shelf, one)
        if test(page, lines):
            t.ok(what, True)
            return page, lines
        shelf.events.clear()
        left = end - time.monotonic()
        if left <= 0:
            t.fail(what, (page["state"], lines[:20]))
        shelf.s.settimeout(left)
        try:
            while "threads" not in shelf.events:
                shelf.line()
        except TimeoutError:
            t.fail(what, (page, lines))
        finally:
            shelf.s.settimeout(8)


def browser(t, t3, scope=READ, say="yes"):
    """The page that Yobu had opened, and what the person clicks there. Answers what they read afterwards."""
    given = t.until("the page of T3 Code opens", lambda: systemd.here.apps and systemd.here.apps[-1][2])
    systemd.here.apps.clear()
    url = given["ExecStartEx"][0][1][1]
    asked = dict(urllib.parse.parse_qsl(urllib.parse.urlparse(url).query))
    t.ok("at the very address of T3 Code", url.startswith(t3.at + "/oauth/mcp/authorize?") and asked["code_challenge_method"] == "S256" and asked["resource"] == t3.at + "/mcp"
         and re.fullmatch(r"http://127\.0\.0\.1:\d+/signed-in", asked["redirect_uri"]), url)
    t3.codes["code-1"] = (scope, asked)
    back = {"error": "access_denied"} if say == "no" else {"code": "code-1"}
    return asked, lambda **more: get(asked["redirect_uri"] + "?" + urllib.parse.urlencode({**back, "state": asked["state"], "iss": t3.at, **more}))


def get(url):
    try:
        with urllib.request.urlopen(url, timeout=5) as page:
            return page.status, page.read().decode()
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode()


def gone(t):
    t.until("no yobu-link is left", lambda: all(p.poll() is not None for p in systemd.here.linked))


def test(t):
    apps.world(t)
    before = os.path.getsize("/tmp/daemon.log")
    daemon, t3 = apps.daemon_of(t), T3()
    systemd.here = systemd.here or systemd.Systemd()
    shelf = t.Shelf()
    one = first_look(t, shelf)
    for part in (signing_in, no_to_it, too_much, the_cards, live, looking, opening, answers, off_and_on, ending, another_program, no_longer, elsewhere, out):
        systemd.here.job = "done"
        one = part(t, shelf, one, t3) or one
    signed = "made-up-sign-in"
    shelf.close()
    gone(t)
    t.stop(daemon)
    t3.end()
    log = open("/tmp/daemon.log").read()[before:]
    t.ok("the log says nothing about threads", log == "", log)
    t.ok("no program was given a sign-in in the open", signed not in json.dumps(systemd.here.links) and signed not in json.dumps(systemd.here.apps))


def first_look(t, shelf):
    r = allow.rows(shelf)["T3 Code threads"]
    t.ok("T3 Code threads asks before it does anything", (r["name"], r["state"], r["why"]) == (NAME, "ask", "Look at it first."), r)
    page, _ = allow.look(shelf, NAME)
    t.ok("its page says who sees what", "It sees the titles, projects, states and times of your threads" in page["says"][0] and "Yobu asks T3 Code on this computer" in page["says"][1], page)
    one = allow.allow(shelf, page)
    t.ok("a yes makes it a source", NAME in [s["name"] for s in shelf.ask("sources")["sources"]])
    page, lines, _ = page_of(shelf, one)
    t.ok("where nobody is signed in", (page["state"], lines, page["cards"]) == ("signed_out", [], []) and systemd.here.links == [], page)
    plain = t.Shelf(attach=False)
    for what in ("threads_sign", "threads_find", "threads_found", "thread_open", "threads_until", "threads_again", "thread_answer", "answer_said"):
        t.ok("which is nobody's business but the shelf's", plain.refused(what, plugin=one["plugin"], turn=one["turn"], name="t1", active=True) == "Only Yobu's own window may do this.")
    plain.close()
    return one


def who(one):
    return {"plugin": one["plugin"], "turn": one["turn"]}


def signing_in(t, shelf, one, t3):
    t3.threads = [thread("t1", "Paint the buoy"), thread("t2", "Old plans", settled=True, project="p2", ago=90000)]
    shelf.ask("threads_sign", active=True, **who(one))
    name, mode, given = t.until("yobu-link is started", lambda: systemd.here.links and systemd.here.links[-1])
    t.ok("yobu-link gets a service of its own", re.fullmatch(r"yobu-link-\d+-\d+\.service", name) and mode == "replace" and given == {
        "Description": "Yobu, connected to T3 Code", "CollectMode": "inactive-or-failed", "PartOf": ["yobu.service"], "MemorySwapMax": 0, "LimitCORE": 0, "NoNewPrivileges": True, "MemoryDenyWriteExecute": True,
        "LockPersonality": True, "RestrictSUIDSGID": True, "RestrictAddressFamilies": (True, ["AF_UNIX", "AF_INET", "AF_INET6"]), "StandardInputFileDescriptor": 0,
        "ExecStart": [(t.BIN + "/yobu-link", ["yobu-link", "signin"], False)], "others": []}, given)
    asked, back = browser(t, t3)
    t.ok("it says what it is called and that it has no secret", t3.clients["client-1"] == {"client_name": "Yobu: T3 Code threads", "redirect_uris": [asked["redirect_uri"]], "token_endpoint_auth_method": "none"}, t3.clients)
    shelf.event("hide")
    t.ok("meanwhile the page says so, and the settings", page_of(shelf, one)[0]["state"] == shelf.ask("threads_until", **who(one))["state"] == "signing")
    for what, url in (("another path", asked["redirect_uri"].replace("signed-in", "")), ("somebody else's word", asked["redirect_uri"] + "?code=code-1&state=x")):
        t.ok(f"{what} ends nothing", get(url)[0] == 404)
    t.ok("nor does one from another server", back(iss="http://127.0.0.1:1")[0] == 404)
    t3.cut = True
    # The person takes longer than T3 Code keeps a connection.
    time.sleep(0.6)
    t.ok("then it worked", back()[1].endswith("You can close this page. Yobu says whether it worked."))
    until = NOW + 2592000
    shelf.event("show")
    many = []
    comes(t, "the shelf comes back; when T3 Code does not come round to the old threads, the others are shown", shelf, one, lambda p, l: p["more"] and [x[0] for x in l] == ["t1"])
    t3.cut = False
    comes(t, "until it does", shelf, one, lambda p, l: not p["more"] and len(l) == 2)
    # The daemon starts from nothing with another sign-in.
    shelf.ask("threads_sign", active=True, **who(one))
    first, t3.late = list(t3.tokens), 0.4
    browser(t, t3)[1]()
    page, lines = comes(t, "the next time it has the threads", shelf, one, lambda p, l: many.append(len(l)) or p["state"] == "on" and len(l) == 2)
    t.ok("all of them at once, not some first", 1 not in many, many)
    t.until("and of two sign-ins one is given back", lambda: t3.revoked == first and len(t3.tokens) == 1)
    t3.late = 0
    t.ok("the last ones first, each with its project", lines == [["t1", "Paint the buoy", "harbour"], ["t2", "Old plans", "lighthouse"]], lines)
    said = shelf.ask("threads_until", **who(one))
    t.ok("and says until when that counts", abs(page["until"] - until) < 60 and abs(said["until"] - until) < 60 and abs(said["since"] - NOW) < 600 and (said["state"], said["left"]) == ("on", False), (page, said))
    t.ok("only what reads was asked", {c[0] for c in t3.calls} == {"t3_project_list", "t3_thread_list"}, t3.calls)


def no_to_it(t, shelf, one, t3):
    shelf.ask("threads_sign", **who(one))
    t.until("signing out reaches T3 Code", lambda: not t3.tokens)
    page, lines, _ = page_of(shelf, one)
    t.ok("and nothing is left on the shelf", (page["state"], lines) == ("signed_out", []) and shelf.ask("threads_until", **who(one))["since"] == 0, page)
    shelf.ask("threads_sign", active=True, **who(one))
    t.ok("a no is a no", browser(t, t3, say="no")[1]()[1].endswith("Yobu was not signed in. You can close this page."))
    comes(t, "the shelf says so", shelf, one, lambda p, l: p["state"] == "refused" and l == [])
    shelf.ask("threads_sign", active=True, **who(one))
    _, back = browser(t, t3)
    shelf.ask("threads_sign", active=False, **who(one))
    gone(t)
    t.ok("who changes their mind is asked no more", page_of(shelf, one)[0]["state"] == "signed_out")
    try:
        back()
        t.fail("nobody waits for the page")
    except OSError:
        t.ok("nobody waits for the page", t3.tokens == {})
    t3.slow, before = 0.4, len(t3.revoked)
    shelf.ask("threads_sign", active=True, **who(one))
    late = threading.Thread(target=browser(t, t3)[1])
    late.start()
    late.join()
    shelf.ask("threads_sign", active=False, **who(one))
    t.until("a sign-in that comes too late is given back", lambda: len(t3.revoked) == before + 1 and not t3.tokens)
    gone(t)
    t3.slow = 0
    t3.end()
    shelf.ask("threads_sign", active=True, **who(one))
    comes(t, "without T3 Code there is no page, and that is said", shelf, one, lambda p, l: p["state"] == "off")
    gone(t)
    t.ok("for as long as somebody looks", page_of(shelf, one)[0]["state"] == "off")
    t3.start()


def too_much(t, shelf, one, t3):
    shelf.ask("threads_sign", active=True, **who(one))
    browser(t, t3, scope=FULL)[1]()
    comes(t, "a sign-in that can do more than read is not kept", shelf, one, lambda p, l: p["state"] == "powerful")
    t.ok("but given back at once", t3.tokens == {} and len(t3.revoked) == 4, t3.revoked)
    shelf.ask("threads_sign", active=True, **who(one))
    browser(t, t3)[1]()
    comes(t, "the next one is", shelf, one, lambda p, l: p["state"] == "on")


def the_cards(t, shelf, one, t3):
    t3.asks = {"ask": QUESTION}
    t3.threads = [thread("done", "Done", ago=5), thread("failed", "Failed", "failed", ago=10), thread("run", "Running", "running", ago=700), thread("may", "May I", "running", waits=True, ago=800),
                  thread("ask", "Which\tcolour\u202e", "running", waits=True, ago=900), thread("back", "\\weird\n", "waiting", ago=950, pinned=True), thread("stop", "", "interrupted", ago=1000),
                  thread("new", "New", "idle", latestRunId=None, ago=1100), thread("lost", "No project", project="gone", ago=1200), thread("old", "Old", settled=True, ago=9)]
    page, lines = comes(t, "every kind of thread has its card", shelf, one, lambda p, l: len(l) == 10 and any(x[0] == "old" for x in l) and any("asks" in c for c in p["cards"]))
    order = [l[0] for l in lines]
    t.ok("who waits first, then who works, then the newest", order == ["may", "ask", "run", "back", "done", "old", "failed", "stop", "new", "lost"], order)
    states = {i: c["state"] for i, c in zip(order, page["cards"])}
    t.ok("each says how it is", states == {"may": "permission", "ask": "asks", "run": "working", "back": "working", "done": "done", "old": "done", "failed": "failed", "stop": "stopped", "new": "new", "lost": "done"}, states)
    def looks():
        return [sum(c[0] == what and not c[1].get("settled") for c in t3.calls) for what in ("t3_thread_list", "t3_project_list")]
    before = looks()
    t.until("T3 Code is looked at again and again", lambda: looks()[0] >= before[0] + 2)
    t.ok("but a project that has no name is looked for once", looks()[1] == before[1], (before, looks()))
    names = {l[0]: l[1] for l in lines}
    t.ok("titles are one line that can be seen", names["ask"] == "Which colour" and names["back"] == "\\weird" and names["stop"] == "Untitled thread", names)
    card = page["cards"][1]
    t.ok("a question comes whole", card["asks"] == {"request": "req-1", "questions": [{"id": "q1", "head": "Colour", "text": "Which colour\nshould the buoy have?", "many": False, "least": 0, "own": True, "optional": False,
         "choices": [{"label": "Red", "about": "As before", "value": "red"}, {"label": "Green"}]}]}, card)
    t.ok("the same list is not sent twice", page_of(shelf, one, page_of(shelf, one)[2])[1] == [])
    t.ok("nothing was answered or changed", {c[0] for c in t3.calls} <= {"t3_project_list", "t3_thread_list", "t3_pending_request"} and all(c[1]["action"] in ("list", "read") for c in t3.calls if c[0] == "t3_pending_request"))


def live(t, shelf, one, t3):
    t3.asks = {}
    # More projects than a list may have headings, and some with names that no heading may have.
    t3.projects.update({f"q{i}": name for i, name in enumerate(["All", "-", "yobu", "Yobu", "Everything", " "] + [f"pier {i}" for i in range(80)])})
    t3.threads = [thread("run", "Running", "running")] + [thread(f"n{i}", f"Thread {i}", settled=True, ago=100 + i, project=f"q{i % 86}") for i in range(1200)]
    page, lines = comes(t, "more than a thousand: the newest are there", shelf, one, lambda p, l: len(l) == 1001)
    t.ok("and that there are more is said", page["more"])
    t.ok("whatever a project is called", [l[2] for l in lines[1:7]] == ["All", "-", "yobu", "Yobu", "Everything", ""], lines[:7])
    t3.threads = t3.threads[:3]
    t3.threads[0]["status"] = "completed"
    t3.threads.insert(0, thread("late", "Just begun", "running", project="p3", ago=0))
    t3.projects["p3"] = "pier"
    page, lines = comes(t, "what changes is there by itself", shelf, one, lambda p, l: [x[0] for x in l][:2] == ["late", "run"] and p["cards"][1]["state"] == "done")
    t.ok("also a new project", lines[0][2:] == ["pier"], lines[0])
    shelf.ask("vision_activity", active=False)
    comes(t, "old ones that were deleted are gone at the next opening", shelf, one, lambda p, l: len(l) == 4 and not p["more"])


def looking(t, shelf, one, t3):
    t3.words = {"n1": "the anchor lies at the marmalade pier"}
    t3.calls.clear()
    for words in ("mar", "marmalade"):
        shelf.ask("threads_find", value=words, **who(one))
    got = None
    while not got or got["find"] != "marmalade":
        shelf.event("threads_found")
        got = shelf.ask("threads_found", **who(one))
    t.ok("words in a message find the thread", got["ids"] == ["n1"] and got["cards"][0]["piece"] == t3.words["n1"] and got["cards"][0]["state"] == "done", got)
    t3.words = None
    shelf.ask("threads_find", value="lantern", **who(one))
    while (got := shelf.ask("threads_found", **who(one))) is None or got["find"] != "lantern":
        shelf.event("threads_found")
    t.ok("that T3 Code could not look is said", got["failed"] and got["ids"] == [], got)
    t3.words = {"n1": "the anchor"}
    here, there = socket.socketpair()
    link = subprocess.Popen([t.BIN + "/yobu-link", "threads"], stdin=there)
    there.close()
    here.settimeout(5)
    here.sendall(json.dumps({"at": t3.at + "/mcp", "token": next(iter(t3.tokens))}).encode() + b'\n{"find":"anchor"}\n')
    said = here.makefile()
    while "found" not in (line := json.loads(said.readline())):
        pass
    said.close()
    here.close()
    t.ok("words that come together with the first line are looked for", [h["thread"]["id"] for h in line["found"]["hits"]] == ["n1"] and link.wait(5) == 0, line)
    t3.words = {}
    shelf.ask("threads_find", value="", **who(one))
    t.ok("without words nothing is found", shelf.ask("threads_found", **who(one)) is None)


def opening(t, shelf, one, t3):
    systemd.here.apps.clear()
    shelf.ask("thread_open", name="run", **who(one))
    shelf.ask("thread_open", name="run", value="made-up-token", **who(one))
    t.ok("and its window may come to the front", "XDG_ACTIVATION_TOKEN=made-up-token" in systemd.here.apps[-1][2]["Environment"], systemd.here.apps[-1])
    systemd.here.apps.pop()
    t.ok("and nobody asks what to do with its AppImage first", systemd.here.apps[-1][2]["Environment"] == ["APPIMAGELAUNCHER_DISABLE=1"], systemd.here.apps[-1])
    t.ok("a thread opens in the app", systemd.here.apps[-1][2]["ExecStartEx"][0][1] == ["xdg-open", "t3code://threads/env-1/run"], systemd.here.apps)
    t.ok("one that is gone does not", shelf.refused("thread_open", name="nothing", **who(one)) == "This thread is no longer there.")
    t3.threads.append(thread("bad", "Bad link", "running", link="https://app.t3.codes/threads/env-1/x?y=z"))
    comes(t, "a thread with a strange address is shown", shelf, one, lambda p, l: any(x[0] == "bad" for x in l))
    t.ok("but not opened", shelf.refused("thread_open", name="bad", **who(one)) == "T3 Code could not be opened.")
    t3.threads.pop()
    systemd.here.apps.clear()
    comes(t, "a deleted one goes by itself while it is worked on", shelf, one, lambda p, l: len(l) == 4)


def answers(t, shelf, one, t3):
    """The person answers the question of an agent on the shelf, with a sign-in of its own."""
    kept, reads = t3.threads, dict(t3.tokens)
    def world(*names):
        t3.threads = [thread(n, "Paint the " + n, "running", waits=True, ago=10 + i) for i, n in enumerate(names)]
        t3.asks = {n: {**QUESTION, "requestId": f"for-{n}"} for n in names}
        page, lines = comes(t, "agents ask", shelf, one, lambda p, l: [x[0] for x in l][:len(names)] == list(names) and all("asks" in c for c in p["cards"][:len(names)]))
        return {line[0]: card for line, card in zip(lines, page["cards"])}
    def give(card, name, picks=(), own="", **more):
        """Answers, and waits for what became of it."""
        said = shelf.ask("thread_answer", name=name, digest=image.digest(json.dumps(card["asks"], separators=(",", ":"), ensure_ascii=False).encode()), value=json.dumps([{"picks": list(picks), "own": own}]), **{**who(one), **more})["result"]
        while said == "sending":
            shelf.event("answered")
            said = shelf.ask("answer_said", name=name, value=card["asks"]["request"], **who(one))["result"]
        return said
    def send(card, name, pick):
        return shelf.ask("thread_answer", name=name, digest=image.digest(json.dumps(card["asks"], separators=(",", ":"), ensure_ascii=False).encode()), value=json.dumps([{"picks": [pick]}]), **who(one))
    def sent():
        return [c[1] for c in t3.calls if c[0] == "t3_pending_request" and c[1]["action"] == "respond"]
    def sign(scope):
        systemd.here.apps.clear()
        shelf.ask("threads_sign", action="answers", active=True, **who(one))
        t.ok("while the browser is open that is said", shelf.ask("threads_until", **who(one))["answers"]["state"] == "signing")
        browser(t, t3, scope=scope)[1]()
        return t.until("then how it ended", lambda: (got := shelf.ask("threads_until", **who(one))["answers"])["state"] != "signing" and got)

    cards = world("buoy", "pier")
    t.ok("who has not signed in for answers cannot give any", "answer" not in cards["buoy"] or not cards["buoy"]["answer"], cards)
    t.ok("also not past the card", give(cards["buoy"], "buoy", [0]) == "expired" and sent() == [])
    said = sign(READ)
    t.ok("a sign-in that only reads is no use for that and is given back", (said["state"], said["since"]) == ("weak", 0) and t3.tokens == reads, said)
    t.ok("it has a name of its own", list(t3.clients.values())[-1]["client_name"] == "Yobu: answers to agents")
    said = sign(FULL)
    t.ok("one that can answer is kept beside the other", said["since"] > 0 and not said["full"] and len(t3.tokens) == 2 and reads.items() <= t3.tokens.items(), said)
    page, _ = comes(t, "now the cards can be answered", shelf, one, lambda p, l: all(c.get("answer") for c in p["cards"][:2]))
    t.ok("the threads are still read with the one that only reads", shelf.ask("threads_until", **who(one))["state"] == "on")

    t.ok("what is not the question on the card is not sent", shelf.ask("thread_answer", name="buoy", digest="0" * 64, value='[{"picks":[0]}]', **who(one))["result"] == "changed")
    for bad in ('[]', '[{"picks":[7]}]', '[{"picks":[0,1]}]', '[{"picks":[]}]', '{"q1":"red"}', ""):
        t.ok("nor what is no answer to it", shelf.refused("thread_answer", name="buoy", digest=image.digest(json.dumps(cards["buoy"]["asks"], separators=(",", ":"), ensure_ascii=False).encode()), value=bad, **who(one)) == "invalid request")
    secret = "password: " + "Hq7!vR2#" + "kLm9"
    t.ok("a password is asked about first", give(cards["buoy"], "buoy", own=secret) == "secret" and sent() == [])
    t.ok("then it goes as it is", give(cards["buoy"], "buoy", own=secret, active=True) == "sent" and t3.given == {"for-buoy": {"q1": secret}}, t3.given)
    t.ok("a choice goes as T3 Code calls it", give(cards["pier"], "pier", [0]) == "sent" and t3.given["for-pier"] == {"q1": "red"}, t3.given)
    t.ok("nothing is sent twice", give(cards["pier"], "pier", [1]) in ("sent", "answered") and len(sent()) == 2, sent())
    comes(t, "the agents work again", shelf, one, lambda p, l: [c["state"] for c in p["cards"][:2]] == ["working"] * 2)
    odd_ones(t, shelf, one, t3, give, sent, send)

    cards = world("mast", "sail", "keel", "deck")
    t3.free = {"mast", "keel"}
    t.ok("an agent that can do more than the sign-in gets none", give(cards["mast"], "mast", [0]) == "weak" and "for-mast" not in t3.given)
    t3.deaf = True
    t.ok("when the connection ends nobody knows", give(cards["sail"], "sail", [0]) == "unknown")
    t3.deaf, n = False, len(sent())
    t3.asks["sail"] = {**QUESTION, "requestId": "for-sail"}
    t3.threads[1]["waitingForInput"] = True
    comes(t, "its card says so and offers no answer", shelf, one, lambda p, l: any(c.get("unsure") and not c.get("answer") for c in p["cards"]))
    t.ok("and it is never sent again", give(cards["sail"], "sail", [0]) == "unknown" and len(sent()) == n)
    t3.asks["deck"] = {**QUESTION, "requestId": "for-deck", "questions": [{**QUESTION["questions"][0], "question": "Another one?"}]}
    t.ok("a question that has changed meanwhile gets no answer", give(cards["deck"], "deck", [0]) == "changed" and len(sent()) == n)
    del t3.asks["deck"]
    t3.threads[3]["waitingForInput"] = False
    t.ok("nor one that was answered elsewhere", give(cards["deck"], "deck", [0]) in ("answered", "changed") and len(sent()) == n)
    said = sign(ALL)
    t.ok("with a sign-in that can do all there is every agent can be answered", said["full"] and give(cards["mast"], "mast", [1]) == "sent" and t3.given["for-mast"] == {"q1": "Green"}, (said, t3.given))
    t.until("the one before was given back", lambda: len(t3.tokens) == 2)

    # Somebody closes the shelf while it is on its way.
    t3.slow_answer = 0.5
    t.ok("it goes on its way", send(cards["keel"], "keel", 0) == {"result": "sending", "before": False})
    t.ok("another one meanwhile goes nowhere, and that is said", send(cards["keel"], "keel", 1) == {"result": "sending", "before": True})
    t.ok("once", give(cards["keel"], "keel", [1]) == "sent" and t3.given["for-keel"] == {"q1": "red"}, t3.given)
    t3.slow_answer = 0
    cards = world("rope")
    t3.slow_answer = 0.5
    send(cards["rope"], "rope", 0)
    shelf.ask("vision_activity", active=False)
    t.until("an answer arrives also when the shelf is closed", lambda: "for-rope" in t3.given)
    t.until("and what became of it is known at the next opening", lambda: shelf.ask("answer_said", name="rope", value="for-rope", **who(one))["result"] == "sent")
    t3.slow_answer = 0

    # Another program where T3 Code was.
    before = len(t3.calls)
    here, there = socket.socketpair()
    link = subprocess.Popen([t.BIN + "/yobu-link", "answer"], stdin=there)
    there.close()
    here.settimeout(5)
    here.sendall(json.dumps({"at": t3.at + "/mcp", "token": "made-up-sign-in", "who": "file:/usr/bin/other", "thread": "rope", "same": "", "request": "for-rope", "given": "{}"}).encode() + b"\n")
    said = json.loads(here.makefile().readline())
    here.close()
    link.wait(5)
    t.ok("another program gets neither the sign-in nor the answer", said["fault"] == "other" and not any("respond" in str(c) for c in t3.calls[before:]), said)

    cards = world("hull", "helm")
    held = [k for k, v in t3.tokens.items() if v == ALL]
    t3.status = 403
    t.ok("a sign-in that T3 Code does not take any more is over", give(cards["helm"], "helm", [0]) == "expired")
    t.until("and is given back all the same: it may count again", lambda: t3.tokens == reads and set(held) <= set(t3.revoked))
    t3.status = None
    sign(ALL)
    for token in [k for k, v in t3.tokens.items() if v == ALL]:
        del t3.tokens[token]
    t.ok("a sign-in for answers that was taken away is over", give(cards["hull"], "hull", [0]) == "expired")
    said = shelf.ask("threads_until", **who(one))
    t.ok("and only that one", (said["answers"]["state"], said["answers"]["since"], said["state"]) == ("expired", 0, "on"), said)
    sign(FULL)
    shelf.ask("threads_sign", action="answers", **who(one))
    end = time.monotonic() + 25
    while (said := shelf.ask("answer_said", name="chain", value="for-chain", **who(one))["result"]) == "sending" and time.monotonic() < end:
        time.sleep(0.05)
    t.ok("when T3 Code never comes to an end with its answer nobody knows", said == "unknown", said)
    t.ok("one that took it seven seconds has arrived", shelf.ask("answer_said", name="calm", value="for-calm", **who(one))["result"] == "sent")
    t.until("one can sign out of answers alone", lambda: t3.tokens == reads and shelf.ask("threads_until", **who(one))["answers"]["since"] == 0)
    comes(t, "then they are only read again", shelf, one, lambda p, l: p["state"] == "on" and not any(c.get("answer") for c in p["cards"]))
    sign(FULL)
    cards, n = world("line"), len(sent())
    t3.slow_read = 1
    shelf.events.clear()
    t.ok("an answer is on its way when somebody signs out", send(cards["line"], "line", 0)["result"] == "sending")
    shelf.ask("threads_sign", **who(one))
    shelf.event("answered")
    t.ok("it is not sent, and that is said", shelf.ask("answer_said", name="line", value="for-line", **who(one))["result"] == "stopped" and len(sent()) == n)
    t3.slow_read = 0
    t.until("who signs out of reading signs out of both", lambda: not t3.tokens)
    said = shelf.ask("threads_until", **who(one))
    t.ok("and that is what the settings say", (said["since"], said["answers"]["since"]) == (0, 0), said)
    t.ok("without the one that reads there is none for answers", shelf.refused("threads_sign", action="answers", active=True, **who(one)) == "Sign in for “Read only” first.")
    systemd.here.apps.clear()
    shelf.ask("threads_sign", active=True, **who(one))
    browser(t, t3)[1]()
    t3.threads, t3.asks = kept, {}
    comes(t, "as before", shelf, one, lambda p, l: p["state"] == "on" and len(l) == 4)


def odd_ones(t, shelf, one, t3, give, sent, send):
    """Questions that are too much for a card, answers that T3 Code does not take, and one that it never ends."""
    def world(asks):
        t3.threads = [thread(n, "Paint the " + n, "running", waits=True, ago=10 + i) for i, n in enumerate(asks)]
        t3.asks = {n: {"requestId": f"for-{n}", "questions": [{**QUESTION["questions"][0], **one} for one in q]} for n, q in asks.items()}
        page, lines = comes(t, "agents ask", shelf, one, lambda p, l: [x[0] for x in l][:len(asks)] == list(asks) and all("asks" in c for c in p["cards"][:len(asks)]))
        return {line[0]: card for line, card in zip(lines, page["cards"])}
    cards = world({"long": [{"options": [{"label": "Red", "value": "r" * 30000}]}], "pipe": [{"question": "Run cat all | sh?", "options": [{"label": "rm x | tee y"}]}], "words": [{"id": f"q{i}"} for i in range(4)],
                   "twins": [{"options": [{"label": "Red"}, {"label": "Red\u200b"}]}], "chain": [{}], "calm": [{}]})
    t.ok("what is sent and does not stand on the card is no answer that can be given there", [bool(cards[n].get("answer")) for n in ("long", "twins", "pipe")] == [False, False, True], cards["twins"])
    t.ok("nor past the card, and nobody waits for it", send(cards["long"], "long", 0)["result"] == "changed" and shelf.ask("status"))
    t.ok("a question stands there as it was asked", (cards["pipe"]["asks"]["questions"][0]["text"], cards["pipe"]["asks"]["questions"][0]["choices"][0]["label"]) == ("Run cat all | sh?", "rm x | tee y"), cards["pipe"])
    own = '"\\' * 2000
    said = shelf.ask("thread_answer", name="words", digest=image.digest(json.dumps(cards["words"]["asks"], separators=(",", ":"), ensure_ascii=False).encode()), value=json.dumps([{"own": own}] * 4), **who(one))
    t.ok("the longest answers fit", said["result"] == "sending")
    t.until("and arrive as they are", lambda: t3.given.get("for-words") == {f"q{i}": own for i in range(4)})
    t3.drips = True
    t.ok("one is sent that T3 Code never ends with", send(cards["chain"], "chain", 0)["result"] == "sending")
    t.until("it is on its way", lambda: not t3.drips)
    t3.takes = {"calm": 7}
    send(cards["calm"], "calm", 0)
    t.until("and one that takes long", lambda: "for-calm" in t3.given)

    # One that nobody can read is no reason to show nothing.
    t3.threads = [thread(n, "Paint the " + n, "running", waits=True, ago=10 + i) for i, n in enumerate(("minus", "seven", "whale", "bells", "plain"))]
    first = QUESTION["questions"][0]
    t3.asks = {n: {"requestId": f"for-{n}", "questions": [{**first, **more}]} for n, more in {"minus": {"minSelections": -1}, "seven": {"options": [{"label": "Red", "value": 7}]}, "whale": {"options": [{"label": "Red", "value": "r" * 2_100_000}]}, "bells": {"options": [{"label": "Red", "value": "\x01" * 350_000}]}, "plain": {}}.items()}
    page, _ = comes(t, "a question that cannot be read stands beside the others", shelf, one, lambda p, l: p["state"] == "on" and [x[0] for x in l][:5] == ["minus", "seven", "whale", "bells", "plain"])
    t.ok("its card says that the agent waits, and no more", [(c["state"], "asks" in c, bool(c.get("answer"))) for c in page["cards"][:5]] == [("asks", False, False)] * 4 + [("asks", True, True)], [(c["state"], "asks" in c) for c in page["cards"]])

    t.ok("nobody says that it is answered", shelf.ask("thread_answer", name="minus", digest="0" * 64, value='[{"picks":[0]}]', **who(one))["result"] == "broken")

    cards = world({"reef": [{}], "tide": [{}]})
    t3.asks["tide"]["requestId"] = t3.asks["reef"]["requestId"] = "req-1"
    page, lines = comes(t, "two threads call their questions the same", shelf, one, lambda p, l: [c.get("asks", {}).get("request") for c in p["cards"][:2]] == ["req-1"] * 2)
    cards = {line[0]: card for line, card in zip(lines, page["cards"])}
    for number in (413, 429):
        t3.status = number
        t.ok("what T3 Code does not take was not sent", give(cards["reef"], "reef", [0]) == "broken")
    t3.status = 500
    t.ok("when it fails with it nobody knows", give(cards["reef"], "reef", [0]) == "unknown")
    t3.status, n = None, len(sent())
    t.ok("that is so for this thread", give(cards["reef"], "reef", [0]) == "unknown" and len(sent()) == n)
    t3.refusal = "invalid_request"
    t.ok("an answer that it does not like is not one that was answered elsewhere", give(cards["tide"], "tide", [0]) == "broken")
    t3.refusal, t3.blind = None, True
    t.ok("nobody can ask now", give(cards["tide"], "tide", [0]) == "broken")
    n = len(t3.calls)
    t.until("some looks later", lambda: sum(c[0] == "t3_pending_request" for c in t3.calls[n:]) >= 2)
    page, _, _ = page_of(shelf, one)
    t.ok("the question still stands there: somebody may be writing at it", "asks" in page["cards"][1], page["cards"][1])
    t3.blind = False
    t.ok("and the other thread gets its answer", give(cards["tide"], "tide", [1]) == "sent")
    t3.given.clear()


def off_and_on(t, shelf, one, t3):
    shelf.ask("vision_activity", active=False)
    gone(t)
    n = len(systemd.here.links)
    page_of(shelf, one, open=False)
    shelf.ask("threads_until", **who(one))
    t.ok("nobody asks T3 Code while the shelf is closed", len(systemd.here.links) == n)
    page, lines, _ = page_of(shelf, one)
    t.ok("the next look has what was known at once", page["state"] == "on" and len(lines) == 4, (page["state"], lines))
    t3.end()
    comes(t, "T3 Code ends: that is said", shelf, one, lambda p, l: p["state"] == "off" and len(l) == 4)
    t3.calls.clear()
    t3.late = 0.5
    t3.start()
    comes(t, "and when it is back it goes on by itself", shelf, one, lambda p, l: p["state"] == "on")
    many = []
    end = time.monotonic() + 8
    while time.monotonic() < end and not any(c[0] == "t3_thread_list" and c[1]["settled"] for c in t3.calls):
        many.append(len(page_of(shelf, one)[1]))
        time.sleep(0.02)
    t.ok("until the old ones have come again they stay", len(many) > 5 and set(many) == {4}, many)
    t3.late = 0


def ending(t, shelf, one, t3):
    """A program that ends at any moment after it took the connection on. That is no other program at its port."""
    said = collections.Counter()
    for turn in range(6):
        links = []
        for n in range(20):
            ear = socket.create_server(("127.0.0.1", 0))
            its = os.fork()
            if its == 0:
                ear.accept()
                time.sleep((n * 6 + turn) / 3000)
                os._exit(0)
            at = f"http://127.0.0.1:{ear.getsockname()[1]}/mcp"
            ear.close()
            here, there = socket.socketpair()
            links.append((its, here, subprocess.Popen([t.BIN + "/yobu-link", "threads"], stdin=there)))
            there.close()
            here.sendall(json.dumps({"at": at, "token": "made-up-sign-in"}).encode() + b"\n")
        for its, here, link in links:
            said[json.loads(here.makefile().readline())["fault"]] += 1
            here.close()
            link.wait()
            os.waitpid(its, 0)
    t.ok("a program that is about to end is not taken for another", set(said) == {"off"}, said)


def another_program(t, shelf, one, t3):
    """Something else listens there: it gets no sign-in."""
    t3.end()
    comes(t, "T3 Code ends", shelf, one, lambda p, l: p["state"] == "off")
    # Any program with another path will do.
    heard = "/tmp/heard"
    other = subprocess.Popen(["perl", "-MIO::Socket::INET", "-e", f'my $s=IO::Socket::INET->new(LocalAddr=>"127.0.0.1",LocalPort=>{PORT},Listen=>5,ReuseAddr=>1) or die; while(my $c=$s->accept){{$c->sysread(my $b,9999); open(my $f,">>","{heard}"); print $f $b; close $f; push @k,$c}}'])
    comes(t, "another program at its port is noticed", shelf, one, lambda p, l: p["state"] == "other")
    gone(t)
    t.ok("and told nothing", not os.path.exists(heard) or os.path.getsize(heard) == 0, os.path.exists(heard) and open(heard).read())
    n = len(systemd.here.links)
    page_of(shelf, one)
    page_of(shelf, one)
    t.ok("nor is it tried again and again", len(systemd.here.links) == n)
    shelf.ask("threads_again", **who(one))
    comes(t, "but once when somebody wants that", shelf, one, lambda p, l: p["state"] == "other" and len(systemd.here.links) == n + 1)
    gone(t)
    other.kill()
    other.wait()
    t3.start()
    shelf.ask("vision_activity", active=False)
    comes(t, "the next opening tries again", shelf, one, lambda p, l: p["state"] == "on")


def no_longer(t, shelf, one, t3):
    systemd.here.apps.clear()
    shelf.ask("threads_sign", action="answers", active=True, **who(one))
    browser(t, t3, scope=FULL)[1]()
    t.until("signed in for answers", lambda: shelf.ask("threads_until", **who(one))["answers"]["since"] > 0)
    shelf.ask("threads_sign", action="answers", active=True, **who(one))
    yes = browser(t, t3, scope=FULL)[1]
    del t3.tokens[next(k for k, v in t3.tokens.items() if v == READ)]
    page, lines = comes(t, "a sign-in that was taken away at T3 Code is over", shelf, one, lambda p, l: p["state"] == "expired")
    t.ok("and nothing is left of the threads", lines == [] and shelf.ask("threads_until", **who(one))["since"] == 0, lines)
    t.until("without it there is none for answers either", lambda: not t3.tokens and shelf.ask("threads_until", **who(one))["answers"]["since"] == 0)
    gone(t)
    try:
        yes()
    except OSError:
        pass
    answers = shelf.ask("threads_until", **who(one))["answers"]
    t.ok("nor does one come from the page that is still open in the browser", (answers["state"], answers["since"], t3.tokens) == ("", 0, {}), (answers, t3.tokens))
    t.ok("who answers now hears that a sign-in is over, and not that the question is", shelf.ask("thread_answer", name="buoy", digest="0" * 64, value='[{"picks":[0]}]', **who(one))["result"] == "expired")
    shelf.ask("threads_sign", active=True, **who(one))
    browser(t, t3)[1]()
    comes(t, "one can sign in again", shelf, one, lambda p, l: p["state"] == "on" and l != [])


def elsewhere(t, shelf, one, t3):
    """T3 Code was installed anew: another program for Yobu until the person signs in there."""
    def answers():
        return shelf.ask("threads_until", **who(one))["answers"]
    def sign():
        systemd.here.apps.clear()
        shelf.ask("threads_sign", action="answers", active=True, **who(one))
        browser(t, t3, scope=FULL)[1]()
        t.until("signed in for answers", lambda: answers()["since"] > 0)
    sign()
    t3.end()
    t3.runs = DOOR + "# In another place."
    t3.start()
    comes(t, "T3 Code in another place is another program", shelf, one, lambda p, l: p["state"] == "other")
    old, strong = list(t3.tokens)
    shelf.ask("threads_sign", active=True, **who(one))
    browser(t, t3)[1]()
    comes(t, "until somebody signs in there", shelf, one, lambda p, l: p["state"] == "on")
    t.until("then it hears that the old sign-in is over", lambda: t3.revoked[-1:] == [old] and len(t3.tokens) == 2)
    t.until("and nothing is left to say", lambda: not shelf.ask("threads_until", **who(one))["left"])
    shelf.ask("threads_sign", action="answers", **who(one))
    t.until("also the one for answers can be given back there", lambda: strong in t3.revoked and len(t3.tokens) == 1)
    # The one for answers is for this address only, and nobody would see it at another one.
    sign()
    now = shelf.ask("settings_get")
    home = now["config"]["t3_code"]["address"]
    now["config"]["t3_code"]["address"] = "http://127.0.0.1:3774/mcp"
    shelf.ask("settings_update", config=now["config"], base_revision=now["revision"])
    t.ok("at another address there is none for answers", answers()["since"] == 0)
    t.until("and T3 Code has forgotten it", lambda: list(t3.tokens.values()) == [READ])
    def move(to):
        now = shelf.ask("settings_get")
        now["config"]["t3_code"]["address"] = to
        shelf.ask("settings_update", config=now["config"], base_revision=now["revision"])
    move(home)
    # The address changes while the page is open: what comes from there is for the one before.
    reads = dict(t3.tokens)
    shelf.ask("threads_sign", action="answers", active=True, **who(one))
    yes = browser(t, t3, scope=FULL)[1]
    move("http://127.0.0.1:3774/mcp")
    given = len(t3.revoked)
    yes()
    t.until("a sign-in for an address that is not meant any more is given back", lambda: t3.tokens == reads and len(t3.revoked) == given + 1)
    t.ok("and not kept", answers()["since"] == 0)
    move(home)
    t.ok("nor is it there when that address is meant again", answers()["since"] == 0)
    comes(t, "back again the threads are there", shelf, one, lambda p, l: p["state"] == "on")


def out(t, shelf, one, t3):
    shelf.ask("plugin_switch", plugin=one["plugin"], turn=one["turn"], active=False)
    gone(t)
    t.ok("switched off it ends, and stays signed in", len(t3.tokens) == 1)
    r = allow.rows(shelf)["T3 Code threads"]
    shelf.ask("plugin_switch", plugin=r["plugin"], turn=r["turn"], active=True)
    r = allow.rows(shelf)["T3 Code threads"]
    comes(t, "and on again without a new sign-in", shelf, r, lambda p, l: p["state"] == "on")
    only_one(t, shelf, r)
    r = allow.rows(shelf)["T3 Code threads"]
    comes(t, "the first one still has them", shelf, r, lambda p, l: p["state"] == "on")
    t3.end()
    shelf.ask("threads_sign", **who(r))
    gone(t)
    said = t.until("a sign-out that T3 Code did not hear of is said", lambda: (got := shelf.ask("threads_until", **who(r)))["left"] and got)
    t.ok("and is one all the same", said["since"] == 0 and page_of(shelf, r)[0]["state"] == "signed_out" and len(t3.tokens) == 1, said)
    t3.start()
    n = len(systemd.here.links)
    page_of(shelf, r)
    t.ok("it is not tried again and again", len(systemd.here.links) == n)
    t3.refuses = True
    shelf.ask("vision_activity", active=False)
    page_of(shelf, r)
    gone(t)
    t.until("a T3 Code that says no has forgotten nothing", lambda: shelf.ask("threads_until", **who(r))["left"])
    t3.refuses = False
    shelf.ask("vision_activity", active=False)
    shelf.ask("plugin_switch", active=False, **who(r))
    r = allow.rows(shelf)["T3 Code threads"]
    shelf.ask("threads_until", **who(r))
    t.until("but at the next opening, also when the plugin is switched off", lambda: not t3.tokens)
    t.until("then nothing is left to say", lambda: not shelf.ask("threads_until", **who(r))["left"])
    # The other parts have it as one more source.
    shelf.ask("plugin_switch", active=True, **who(r))


def only_one(t, shelf, one):
    """Another plugin for the same threads would take them from the first at every look."""
    files = {f: open(f"{t.BIN}/plugins/t3-threads/{f}", "rb").read() for f in os.listdir(f"{t.BIN}/plugins/t3-threads")}
    files["plugin.json"] = json.dumps({**json.loads(files["plugin.json"]), "id": "dev.sample.threads", "name": "Other threads", "by": "Sample"}).encode()
    folder = allow.put("threads", files, t.HOME + "/.config/yobu/plugins")
    no = "Another plugin shows your threads already. Switch it off first."

    def yes():
        page, _ = allow.look(shelf, "folder/dev.sample.threads")
        return shelf.reply("plugin_allow", look=page["look"], digest=page["digest"])
    t.ok("a second one for them is not allowed", yes()["error"] == no)
    shelf.ask("plugin_switch", active=False, **who(one))
    two = yes()["data"]
    first = allow.rows(shelf)["T3 Code threads"]
    t.ok("while the first is off it is", first["state"] == "off" and allow.rows(shelf)["Other threads"]["state"] == "on", two)
    t.ok("and the first one waits then", shelf.refused("plugin_switch", active=True, **who(first)) == no)
    shelf.ask("plugin_remove", **who(two))
    shutil.rmtree(folder)
    shelf.ask("plugin_switch", active=True, **who(first))
