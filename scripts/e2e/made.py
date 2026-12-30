"""What a plugin makes of a clip, from the click to the paste. `t` is e2e.py with its helpers."""
import os, random, time
import allow, systemd

NAME, ODD = "yobu/app.yobu.text-tools", "folder/dev.sample.odd"
NOTHING, GONE, COVERED, CHANGED = "Nothing can be done with this text.", "This result is not there any more.", "This clip is hidden, so no plugin gets it.", "This plugin changed. Look again."
MARKER = "marmalade-in-a-marker"
LINK = "https://page.test/made?day=sunday&utm_source=mail"


def test(t):
    allow.MINE, allow.KEPT = t.HOME + "/.config/yobu/plugins", t.HOME + "/.local/share/yobu/plugins"
    before = os.path.getsize("/tmp/daemon.log")
    daemon = t.start_daemon()
    shelf = t.Shelf()
    shelf.seen = {i["id"] for i in shelf.items(limit=1000)}
    before_us = set(shelf.seen)
    # A favourite would stand before the newest.
    stars = [i["id"] for i in shelf.items(limit=1000) if i["favorite"]]
    for id in stars:
        shelf.act(id, "unfavorite")
    ours = yes(t, shelf)
    odd = stranger(t, shelf)
    for part in (tools, only_what_fits, answers, links, secrets, let_go):
        part(t, shelf, ours, odd, daemon)
    links_after_a_restart = shelf.with_word("page.test/made")
    shelf.close()
    t.stop(daemon)
    log = open("/tmp/daemon.log").read()[before:]
    t.ok("the log says nothing of a text, an answer or an address", log == "", log)
    daemon = t.start_daemon()
    shelf = t.Shelf()
    again = {i["id"]: i for i in shelf.with_word("page.test/made")}
    t.ok("the marks are there after a restart", links_after_a_restart != [] and all(again[i["id"]]["metadata"] == i["metadata"] for i in links_after_a_restart), again)
    for i in shelf.items(limit=1000):
        if i["id"] not in before_us:
            shelf.act(i["id"], "delete")
    for id in stars:
        shelf.act(id, "favorite")
    allow.clean()
    shelf.close()
    t.stop(daemon)


def yes(t, shelf):
    r = allow.rows(shelf)["Text tools"]
    t.ok("Text tools asks before it does anything", (r["name"], r["state"]) == (NAME, "ask") and shelf.ask("sources")["tools"] == [], r)
    page, _ = allow.look(shelf, NAME)
    t.ok("its page says what its code sees and which buttons it has", "It sees the whole text of the clip you use it on" in page["says"][0] and "Remove tracking" in page["buttons"], page)
    one = allow.allow(shelf, page)
    got = shelf.ask("sources")
    t.ok("a yes brings the tools, and no source", {x["title"] for x in got["tools"]} == {"Text tools"} and NAME not in [s["name"] for s in got["sources"]], got)
    return one


def stranger(t, shelf):
    files = {f: open(f"/tmp/plugins/odd/{f}", "rb").read() for f in os.listdir("/tmp/plugins/odd")}
    allow.put("odd", files)
    return allow.allow(shelf, allow.look(shelf, ODD)[0])


def begin(shelf, one, clip, action):
    return shelf.ask("run", plugin=one["plugin"], turn=one["turn"], id=clip["id"], action=action)["run"]


def over(shelf, run):
    while True:
        got = shelf.line()
        if got.get("event") == "ran" and got["run"] == run:
            return


def made(shelf, one, clip, action):
    """The run, and what came of it: the answer with its text, or the sentence that says why there is none."""
    run = begin(shelf, one, clip, action)
    over(shelf, run)
    got = shelf.reply("run_result", run=run)
    if not got["ok"]:
        return run, got["error"], None
    head = got["data"]
    original, text = shelf.f.read(head["original"]).decode(), shelf.f.read(head["size"]).decode()
    return run, dict(head, was=original), text


def copied(t, shelf, text, covered=False, **more):
    t.copy(text)
    return shelf.newest(lambda i: i["sensitive"] == covered and all(i[k] == v for k, v in more.items()), "a clip for a tool: " + text[:40])


def tools(t, shelf, ours, odd, daemon):
    note = copied(t, shelf, "pear\nApple\n\nfig")
    count = len(shelf.items(limit=1000))
    run, head, text = made(shelf, ours, note, "sort")
    t.ok("a tool makes another text of a clip", text == "\nApple\nfig\npear" and head["was"] == "pear\nApple\n\nfig" and (head["title"], head["label"], head["sensitive"], head["hosts"]) == ("Text tools", "Sort lines", False, []), head)
    t.ok("until it is used there is no clip of it", len(shelf.items(limit=1000)) == count)
    got = shelf.ask("run_end", run=run, action="copy")
    mine = shelf.items(limit=1)[0]
    t.ok("copied, it is a clip that says who made it", t.pasted() == text.encode() and str(got["activated"]) == mine["id"] != note["id"] and mine["metadata"]["made"] == "Text tools" and mine["source"]["name"] == "Text tools", mine)
    t.ok("and the one it was made of is as it was", shelf.bytes(note["id"])[1] == b"pear\nApple\n\nfig")
    t.ok("nobody can use it twice", shelf.refused("run_end", run=run, action="copy") == GONE and shelf.refused("run_result", run=run) == GONE)
    long = copied(t, shelf, "a lantern by the pier\n" * 3000)
    run, head, text = made(shelf, ours, long, "large")
    shelf.ask("run_end", run=run, action="copy")
    now = shelf.items(limit=1)[0]
    t.ok("a long one is a clip like any other, at once", now["sensitive"] is False and now["id"] != long["id"] and t.KEEP_OUT not in t.offered() and t.pasted() == text.encode(), (now, t.offered()))
    code = copied(t, shelf, '{"b": [1.50, 2],"a":{}}', kind="code")
    t.ok("JSON is laid out, and every number stays as it is written", made(shelf, ours, code, "json_lines")[2] == '{\n  "b": [\n    1.50,\n    2\n  ],\n  "a": {}\n}')
    run, head, text = made(shelf, ours, code, "json_short")
    query = copied(t, shelf, "SELECT id, name FROM boats WHERE harbour = 'Pier 9' AND length > 12 ORDER BY name;", kind="code")
    t.ok("SQL has a line for each part", made(shelf, ours, query, "sql_lines")[2] == "SELECT\n  id,\n  name\nFROM boats\nWHERE harbour = 'Pier 9'\n  AND length > 12\nORDER BY name;")
    # As many pieces as a text can have: neither the memory nor the time runs out.
    big = copied(t, shelf, "SELECT id FROM boats WHERE harbour = 'Pier 9' ORDER BY name;\nSELECT " + "on," * 249000 + "a FROM boats;", kind="code")
    ask = dict(plugin=ours["plugin"], turn=ours["turn"], id=big["id"], action="sql_lines")
    t.until("a very long query is judged", lambda: shelf.reply("run", **ask)["ok"], 20)
    at = time.monotonic()
    got = made(shelf, ours, big, "sql_lines")
    t.ok("and it is laid out", got[2] == "SELECT id\nFROM boats\nWHERE harbour = 'Pier 9'\nORDER BY name;\n\nSELECT\n" + "  on,\n" * 249000 + "  a\nFROM boats;", got[1])
    print(f"    in {time.monotonic() - at:.2f} s")
    plain = copied(t, shelf, "harbour at nine")
    run, head, text = made(shelf, odd, plain, "same")
    count = len(shelf.items(limit=1000))
    shelf.ask("run_end", run=run, action="copy")
    now = shelf.items(limit=1)[0]
    t.ok("a text that stayed the same is the clip that it was", now["id"] == plain["id"] and "made" not in now["metadata"] and len(shelf.items(limit=1000)) == count, now)
    t.ok("a text that it is not for says so", made(shelf, ours, plain, "sort")[1] == NOTHING)
    # Nothing of one text is there with the next.
    for _ in range(3):
        made(shelf, odd, copied(t, shelf, MARKER + str(random.random())), "same")
    t.ok("nothing of an earlier text comes with a later one", MARKER not in made(shelf, odd, plain, "twice")[2])


def only_what_fits(t, shelf, ours, odd, daemon):
    note = copied(t, shelf, "a lantern for a tool")
    p = {"plugin": ours["plugin"], "turn": ours["turn"], "id": note["id"]}
    plain = t.Shelf(attach=False)
    for method in ("run", "run_result", "run_end"):
        t.ok(f"{method} is for the shelf alone", plain.refused(method, run=1, action="large", **p) == "Only Yobu's own window may do this.")
    plain.close()
    emoji = next(x for x in shelf.ask("sources")["sources"] if x["name"] == "yobu/app.yobu.emoji")
    t.copy(t.written("A pier"), "image/png")
    picture = shelf.newest(lambda i: i["kind"] == "image", "a picture for a tool")
    refused = [
        ("a tool that there is not", dict(p, action="nothing"), "This plugin changed. Look again."), ("an older turn", dict(p, turn=ours["turn"] - 1, action="large"), "This plugin changed. Look again."),
        ("a plugin without tools", dict(p, plugin=emoji["plugin"], turn=emoji["turn"], action="large"), "This plugin cannot do that."), ("a clip that is gone", dict(p, id="99999999", action="large"), "This clip is not there any more."),
        ("a tool for another kind", dict(p, action="clean_link"), "This tool is not for this clip."),
        ("a covered clip", dict(p, id=copied(t, shelf, "password: hunter2hunter2", covered=True)["id"], action="large"), COVERED),
        ("a picture", dict(p, id=picture["id"], action="large"), "This tool is not for this clip."),
        ("a long text", dict(p, id=copied(t, shelf, "a lantern " * 100001, kind="text")["id"], action="large"), "The text is too long for a plugin."),
    ]
    for what, params, why in refused:
        t.ok(f"not for {what}", (got := shelf.refused("run", **params)) == why, got)
    shelf.act(note["id"], "hide")
    t.ok("nor one that was hidden by hand", shelf.refused("run", action="large", **p) == COVERED)
    t.ok("and none of that started a program", [c for c in children(daemon) if "yobu-plug" in c] == [], children(daemon))
    # Its secret stands far behind the first piece: it is covered only once all of it was looked at.
    t.copy("a line of a log\n" * 20000 + "password = Tr0ub4dor-made-up-9\n")
    late = t.until("a long text with a secret at its end", lambda: next((i for i in shelf.items(limit=1) if i["preview"].startswith("a line of a log") or i["sensitive"]), None))
    shelf.seen.add(late["id"])
    t.ok("a text is not handed over while it is judged, nor after it", shelf.refused("run", action="large", **dict(p, id=late["id"])) == COVERED)
    t.until("it is judged", lambda: shelf.ask("status")["items"] and next(i for i in shelf.items(limit=5) if i["id"] == late["id"])["sensitive"])


def children(daemon):
    out = []
    for p in systemd.children(daemon.pid):
        try:
            out.append(open(f"/proc/{p}/cmdline").read())
        except OSError:
            pass
    return out


def answers(t, shelf, ours, odd, daemon):
    note = copied(t, shelf, "a lantern for the odd one")
    for action, why in [("hidden", "The answer has new characters that cannot be seen."), ("huge", "The answer is too long.")]:
        t.ok(f"an odd answer is not let in: {action}", (got := made(shelf, odd, note, action)[1]) == why, got)
    run, head, text = made(shelf, ours, note, "large")
    t.ok("the tools of others go on", text == "A LANTERN FOR THE ODD ONE")
    # The third time in a day that is no accident. Until then the daemon answers others while a tool hangs.
    plain, slow = t.Shelf(attach=False), []
    run = begin(shelf, odd, note, "hang")
    end = time.monotonic() + 0.8
    while time.monotonic() < end:
        at = time.monotonic()
        plain.items(limit=5)
        slow.append(time.monotonic() - at)
        time.sleep(0.01)
    t.ok("a tool that hangs holds up nobody", max(slow) < 0.1, max(slow))
    over(shelf, run)
    t.ok("the third failure says what it was, and what came of it", (got := shelf.refused("run_result", run=run)).endswith(" It is switched off now.") and len(got) > 30, got)
    plain.close()
    t.until("a tool that fails three times a day is switched off", lambda: allow.rows(shelf)["Odd"]["state"] == "off")
    t.ok("and does nothing then", shelf.refused("run", plugin=odd["plugin"], turn=odd["turn"], id=note["id"], action="same") in ("This plugin cannot do that.", "This plugin changed. Look again."))
    r = allow.rows(shelf)["Odd"]
    shelf.ask("plugin_switch", plugin=r["plugin"], turn=r["turn"], active=True)
    r = allow.rows(shelf)["Odd"]
    odd.update(plugin=r["plugin"], turn=r["turn"])


def links(t, shelf, ours, odd, daemon):
    link = copied(t, shelf, LINK, kind="url")
    t.ok("a link of a person can be opened", "open" in [a["id"] for a in link["actions"]], link["actions"])
    run, head, text = made(shelf, ours, link, "clean_link")
    t.ok("the link without what follows people", text == "https://page.test/made?day=sunday" and head["hosts"] == [], (text, head))
    shelf.ask("run_end", run=run, action="copy")
    mine = shelf.items(limit=1)[0]
    t.ok("one's own link with less in it can be opened, and is not looked up", mine["kind"] == "url" and (mine["metadata"]["quiet"], mine["metadata"]["made"]) == (True, "Text tools") and "open" in [a["id"] for a in mine["actions"]]
         and shelf.act(mine["id"], "open")["url"] == text and "A plugin wrote this link" in shelf.refused("url_source", id=mine["id"]), mine)
    shelf.act(mine["id"], "delete")
    again = copied(t, shelf, "https://page.test/made?day=sunday", kind="url")
    t.ok("copied by somebody, the same address is like any other", "quiet" not in again["metadata"] and "made" not in again["metadata"] and "open" in [a["id"] for a in again["actions"]], again)
    # Any other change makes it the link of the plugin.
    link = copied(t, shelf, "https://page.test/Large?Day=Sunday", kind="url")
    # An address inside another text is one as well, however somebody copies it out of there.
    run, head, text = made(shelf, odd, link, "twice")
    shelf.ask("run_end", run=run, action="copy")
    mine = shelf.items(limit=1)[0]
    t.ok("one that a plugin wrote is never opened", mine["kind"] == "url" and mine["metadata"]["quiet"] is True and "open" not in [a["id"] for a in mine["actions"]] and "A plugin wrote this link" in shelf.refused("action", id=mine["id"], action="open"), mine)
    code = copied(t, shelf, '{"a":"https://page.test/inside","b":["https://page.test/list"]}', kind="code")
    made(shelf, ours, code, "json_lines")
    for inside in ("https://page.test/inside", "https://page.test/list"):
        got = copied(t, shelf, inside, kind="url")
        t.ok("nor one that stood inside a result", got["metadata"].get("quiet") is True and "open" not in [a["id"] for a in got["actions"]], got)
    # A site that the text did not have is kept as such.
    note = copied(t, shelf, "https%3A%2F%2Fnew-site.test%2Fa")
    run, head, text = made(shelf, ours, note, "decode")
    t.ok("a new site is named, and kept before anybody sees the result", head["hosts"] == ["new-site.test"] and [h["host"] for h in shelf.ask("plugins")["hosts"]] == ["new-site.test"], head)
    other = copied(t, shelf, "https://new-site.test/another", kind="url")
    t.ok("no link to it is opened", other["metadata"].get("quiet") is True, other)
    shelf.ask("host_forget", value="new-site.test")
    many = copied(t, shelf, " ".join(f"https%3A%2F%2Fsite{i}.test" for i in range(20)))
    t.ok("an answer with many new sites is refused", made(shelf, ours, many, "decode")[1] == "The answer has links to too many new sites.")
    many = copied(t, shelf, " ".join(f"HTTPS://PAGE.TEST/{i}" for i in range(4200)))
    t.ok("and one with more links than can be kept", made(shelf, ours, many, "small")[1] == "The answer has too many links.")


def secrets(t, shelf, ours, odd, daemon):
    note = copied(t, shelf, "cGFzc3dvcmQ6IFRyMHViNGRvci1tYWRlLXVwLTk=")
    if note["sensitive"]:
        t.fail("the made-up Base64 is taken for a secret itself")
    run, head, text = made(shelf, ours, note, "decode")
    t.ok("an answer that looks like a secret says so", head["sensitive"] is True and text == "password: Tr0ub4dor-made-up-9", head)
    t.ok("and is not used until it was shown", shelf.refused("run_end", run=run, action="copy") == "This result looks like a secret. Show it first.")
    shelf.ask("run_end", run=run, action="copy", active=True)
    t.ok("after that it is a covered clip", t.pasted() == text.encode() and shelf.items(limit=1)[0]["sensitive"], shelf.items(limit=1)[0])


def let_go(t, shelf, ours, odd, daemon):
    note = copied(t, shelf, "a lantern to let go of")
    p = {"plugin": odd["plugin"], "turn": odd["turn"], "id": note["id"]}
    still = lambda: not [c for c in children(daemon) if "yobu-plug" in c]
    for what, how in [("Esc", lambda run: shelf.ask("run_end", run=run, action="drop")), ("another run", lambda run: made(shelf, ours, note, "large")), ("closing the shelf", lambda run: (shelf.open(), None))]:
        for _ in range(4):
            run = shelf.ask("run", action="hang", **p)["run"]
            time.sleep(random.random() * 0.05)
            how(run)
            t.until(f"{what} ends the program", still, 1.0)
            t.ok(f"and nothing comes of it: {what}", shelf.refused("run_result", run=run) == GONE)
    run, _, _ = made(shelf, ours, note, "large")
    shelf.act(note["id"], "hide")
    t.ok("a clip that was hidden since gives nothing any more", shelf.refused("run_result", run=run) == COVERED and shelf.refused("run_end", run=run, action="copy") == COVERED)
    note = copied(t, shelf, "a lantern before the switch")
    run, _, _ = made(shelf, ours, note, "large")
    r = allow.rows(shelf)["Text tools"]
    shelf.ask("plugin_switch", plugin=r["plugin"], turn=r["turn"], active=False)
    t.ok("nor does a plugin that was switched off since", shelf.refused("run_end", run=run, action="copy") == CHANGED and shelf.ask("sources")["tools"] == [x for x in shelf.ask("sources")["tools"] if x["title"] == "Odd"])
    r = allow.rows(shelf)["Text tools"]
    shelf.ask("plugin_switch", plugin=r["plugin"], turn=r["turn"], active=True)
    r = allow.rows(shelf)["Text tools"]
    ours.update(plugin=r["plugin"], turn=r["turn"])
