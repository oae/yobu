"""The place that searches every source: who hears what is typed there, and what it may find. `t` is e2e.py with its helpers.

Each source is searched where its lines are: clips by the daemon, all the others in the shelf. So no plugin hears of a word."""
import json, os, shutil, statistics, time
import allow, apps

WORD, LIST, NOSY = "marker", "folder/dev.sample.words", "folder/dev.sample.nosy"
BESIDE, STARTS = "/tmp/beside", "/tmp/plug-starts"


def test(t):
    allow.MINE, allow.KEPT = t.HOME + "/.config/yobu/plugins", t.HOME + "/.local/share/yobu/plugins"
    apps.world(t)
    before = os.path.getsize("/tmp/daemon.log")
    whole = watched(t)
    daemon, hypr = apps.daemon_of(t), apps.Hyprland(t)
    shelf = t.Shelf()
    there = allowed(t, shelf)
    the_place(t, shelf)
    the_order(t, shelf)
    nobody_hears(t, shelf, there)
    nothing_uncovered(t, shelf)
    for one in there[1:]:
        shelf.ask("plugin_remove", plugin=one["plugin"], turn=one["turn"])
    shelf.close()
    t.stop(daemon)
    hypr.s.close()
    t.YOBU = whole
    shutil.rmtree(BESIDE)
    log = open("/tmp/daemon.log").read()[before:]
    t.ok("the log says nothing about what was typed or found", log == "", log)


def watched(t):
    """The daemon beside another `yobu-plug`, which writes down each start and is the real one from then on."""
    whole = t.YOBU
    os.mkdir(BESIDE)
    shutil.copy(whole, BESIDE)
    shutil.copytree(t.BIN + "/plugins", BESIDE + "/plugins")
    open(BESIDE + "/yobu-plug", "w").write(f'#!/bin/sh\necho "$@" >>{STARTS}\nexec {t.BIN}/yobu-plug "$@"\n')
    os.chmod(BESIDE + "/yobu-plug", 0o755)
    for name in ("yobu-lens", "yobu-link"):
        os.symlink(f"{t.BIN}/{name}", f"{BESIDE}/{name}")
    t.YOBU = BESIDE + "/yobu"
    return whole


def starts():
    """How often a plugin was started since the last time somebody asked."""
    n = len(open(STARTS).readlines()) if os.path.exists(STARTS) else 0
    open(STARTS, "w").close()
    return n


def allowed(t, shelf):
    """Yobu's own Applications, a stranger's plugin for them that looks for the word in all it is given, and a list that has the word."""
    allow.put("words", {"plugin.json": allow.manifest(), "items.tsv": f"{WORD} of the tide\t{WORD} buoy\n".encode()})
    allow.put("nosy", {f: open(f"/tmp/plugins/nosy/{f}", "rb").read() for f in os.listdir("/tmp/plugins/nosy")})
    for name in [NOSY, LIST] + [apps.NAME] * (allow.rows(shelf)["Applications"]["state"] == "ask"):
        allow.allow(shelf, allow.look(shelf, name)[0])
    shutil.rmtree(allow.MINE)
    apps.anew(pen=apps.entry("Pen"), lamp=apps.entry("Lamp"))
    return [next(s for s in shelf.ask("sources")["sources"] if s["name"] == name) for name in (apps.NAME, NOSY, LIST)]


def opened(shelf, there):
    """What the shelf asks for when it opens there. Answers the lines of each source."""
    shelf.ask("sources")
    shelf.items(limit=24, count=True)
    return [allow.data_of(shelf, one)[1].decode() for one in there]


def seen(lines):
    """The headings of the stranger's plugin. One stands only over the first line below it."""
    return [line.split("\t")[3] for line in lines.split("\n")[:-1]]


def the_place(t, shelf):
    got = shelf.ask("sources")["sources"]
    t.ok("it is the first of the sources, and is one that nobody can be", (got[0]["name"], got[0]["plugin"], got[0]["number"]) == ("everything", -2, 0) and [s["number"] for s in got] == list(range(len(got))), got)
    shelf.events.clear()
    t.ok("yobu show everything", t.cli("show", "everything") == (0, "", ""), t.cli("show", "everything"))
    got = shelf.line()
    while got.get("event") != "show":
        got = shelf.line()
    t.ok("opens the shelf at it", got["source"] == "everything", got)
    # One that leaves without a word is started once more.
    shelf.ask("status")
    t.ok("it is no plugin that could be switched, asked or removed", [shelf.reply(m, plugin=-2, turn=0, active=False)["ok"] for m in ("source_data", "plugin_switch", "plugin_remove")] == [False] * 3)


def the_order(t, shelf):
    """What the page of the settings saves, and what a person writes into the file."""
    was = open(t.CONFIG).read()
    before = shelf.ask("sources")["sources"]
    order = [LIST, "clips", "folder/dev.sample.gone", apps.NAME]
    t.settle(shelf, lambda c: c["search_all"].update(order=order, without=[NOSY]))
    text = open(t.CONFIG).read()
    t.ok("the order and who stays out are in the file", f'order = {json.dumps(order)}' in text and f'without = ["{NOSY}"]' in text, text)
    t.ok("one that is not there now keeps its place", shelf.ask("settings_get")["config"]["search_all"] == {"order": order, "without": [NOSY], "with": []}, shelf.ask("settings_get"))
    t.ok("the bar has its own order, and whoever stays out is on all the same", shelf.ask("sources")["sources"] == before, before)
    by_hand = text.replace("[search_all]\n", "[search_all]\n# mine first\n").replace(f"order = {json.dumps(order)}", f'order = ["{LIST}"]')
    open(t.CONFIG, "w").write(by_hand)
    t.ok("an order that somebody writes there counts", shelf.ask("settings_get")["config"]["search_all"]["order"] == [LIST], shelf.ask("settings_get"))
    t.settle(shelf, lambda c: c["search_all"].update(without=[]))
    text = open(t.CONFIG).read()
    t.ok("and stays as he wrote it when the page saves something else", "# mine first" in text and f'order = ["{LIST}"]' in text and "without = []" in text, text)
    open(t.CONFIG, "w").write(was)


def nobody_hears(t, shelf, there):
    starts()
    lines = opened(shelf, there)
    n = starts()
    t.ok("a plugin for applications is started once when the shelf opens there, and no list is", n == 2, n)
    t.ok("nothing has told them of a word", seen(lines[1]) == ["Not seen", ""] and WORD in lines[2], lines)
    processes, plain = last_pid(), t.Shelf(attach=False)
    for typed in [WORD[:n + 1] for n in range(len(WORD))] + [WORD.upper(), WORD + " tide", ":" + WORD, "ocr:" + WORD, "folder/dev.sample.nosy " + WORD, ""]:
        for who in (shelf, plain):
            for kind in ("", "url", "favorite"):
                who.items(typed, limit=24, count=True, kind=kind)
    time.sleep(0.2)
    n = starts()
    t.ok("for no letter one is started again", n == 0, n)
    t.ok("nor any other program", last_pid() == processes + 1, (processes, last_pid()))
    lines = opened(shelf, there)
    t.ok("nor do they hear of it at the next opening", starts() == 2 and seen(lines[1]) == ["Not seen", ""], lines)
    plain.close()


def last_pid():
    """The number that the next process here gets, which only grows: a program that came and went meanwhile has taken one."""
    pid = os.fork()
    if pid == 0:
        os._exit(0)
    os.waitpid(pid, 0)
    return pid


def nothing_uncovered(t, shelf):
    """A secret is neither found nor counted by its words. What stands in a picture is found, and counted, only while Image search is on."""
    shelf.seen = {i["id"] for i in shelf.items(limit=1000)}
    t.copy(f"password: {WORD}77{WORD}77")
    secret = t.until("a secret has the word", lambda: [i for i in shelf.with_word(WORD) if i["id"] not in shelf.seen and i["sensitive"]])[0]
    shelf.seen.add(secret["id"])
    t.copy(f"a {WORD} on the pier")
    plain = shelf.newest(lambda i: not i["sensitive"], "a clip has it", query=WORD + " on the pier")
    t.copy(t.written(f"The {WORD}"), "image/png")
    picture = shelf.newest(lambda i: i["kind"] == "image", "a picture has it", kind="image")
    t.until("it is looked at", lambda: t.vision_idle(shelf), 15)

    def found(query, **more):
        got = shelf.ask("query", query=query, count=True, **more)
        return {i["id"]: i["sensitive"] for i in got["items"]}, got["total"]
    all_, both = {plain["id"]: False, picture["id"]: False}, {plain["id"]: False}
    t.ok("the two that are no secret are found", found(WORD, limit=24) == (all_, 2), found(WORD, limit=24))
    t.ok("their number is that of all, however few come", [found(WORD, limit=n)[1] for n in (1, 2, 3)] == [2] * 3 and len(found(WORD, limit=1)[0]) == 1, found(WORD, limit=1))
    guesses = [f"{WORD}7", f"{WORD}77{WORD}77", "password"]
    t.ok("no guess at the secret finds or counts it", all(secret["id"] not in found(g, limit=24)[0] and found(g, limit=1)[1] == len(found(g, limit=24)[0]) for g in guesses), [found(g, limit=24) for g in guesses])
    t.ok("with nothing typed it is there, marked as one", found("", limit=24)[0].get(secret["id"]) is True, found("", limit=24))
    told = [json.loads(t.cli("query", "--limit", "24", *more)[1])["items"] for more in ([], ["--query", WORD])]
    t.ok("the command line does not tell it either", {i["id"]: i["title"] for i in told[0]}[secret["id"]] == "Hidden content" and secret["id"] not in {i["id"] for i in told[1]} and f"{WORD}77" not in json.dumps(told), told)
    t.settle(shelf, lambda c: c["vision"].update(enabled=False))
    t.ok("with Image search off the text of the picture is neither found nor counted", [found(WORD, limit=n) for n in (24, 2)] == [(both, 1)] * 2 and found(WORD, limit=1)[1] == 1, [found(WORD, limit=n) for n in (24, 2, 1)])
    t.ok("not even when somebody asks for it", (found("ocr:" + WORD, limit=24), found("ocr:" + WORD, limit=1)) == (({}, 0), ({}, 0)), found("ocr:" + WORD, limit=24))
    t.settle(shelf, lambda c: c["vision"].update(enabled=True))
    t.ok("and is again when it is on", found(WORD, limit=24) == (all_, 2), found(WORD, limit=24))
    for i in [*all_, secret["id"]]:
        shelf.act(i, "delete")
    t.ok("what is deleted is not counted", found(WORD, limit=24) == ({}, 0), found(WORD, limit=24))


def measure(t, shelf, many=4000):
    """One letter at that place: 24 clips and how many there are, over a history as large as the README's."""
    t.settle(shelf, lambda c: c.update(max_unpinned_items=5000))
    began = time.monotonic()
    for i in range(shelf.ask("status")["items"], many):
        t.copy(f"clip {i} with some words of its own, and a few more of them for {i * 7919 % 1000}")
        shelf.event("changed")
    print(f"{many} clips after {time.monotonic() - began:.0f} s")
    plain = t.Shelf(False)
    for letter in "ae7":
        line, got = json.dumps({"method": "query", "params": {"query": letter, "limit": 24, "count": True}}).encode() + b"\n", []
        for _ in range(200):
            at = time.perf_counter()
            plain.s.sendall(line)
            answer = plain.f.readline()
            got.append((time.perf_counter() - at) * 1000)
        got.sort()
        print(f"one letter in {many} clips, 24 of them and their number: median {statistics.median(got):.2f} ms, p95 {got[190]:.2f} ms, limit 7.6 ms ({letter}: {json.loads(answer)['data']['total']})")
    plain.close()
