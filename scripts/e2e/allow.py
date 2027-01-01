"""Who may ask for what about plugins, and what a yes is good for, with the real programs. `t` is e2e.py with its helpers.

Whoever writes a plugin, puts folders where Yobu looks for them, or runs a program as the person is hostile here."""
import json, os, platform, re, shutil, socket, struct, threading, time
import image

# What `own_request` in own.blood has. For all of it a person has clicked or pressed a key on what Yobu drew.
OWN = ["update", "sources", "source_data", "entry", "plugin_look", "plugin_allow", "plugin_switch", "plugin_remove", "plugin_told", "plugin_option", "plugin_forget",
       "plugin_failed", "host_forget", "run", "run_result", "run_end", "start", "about"]
REFUSED, CHANGED, OLD = "Only Yobu's own window may do this.", "This plugin changed. Look again.", "Needs a newer Yobu."
OWN_IMAGE = "arm64.img" if platform.machine() == "aarch64" else "x64.img"
TOOL, LIST = "folder/dev.sample.lines", "folder/dev.sample.words"


def digest_of(files):
    """The digest of a plugin, after its description, not after Yobu's code."""
    return image.digest(b"".join(n.encode() + b"\0" + struct.pack("<Q", len(b)) + bytes.fromhex(image.digest(b)) for n, b in sorted(files.items())))


def manifest(**more):
    return json.dumps({"yobu": 1, "id": "dev.sample.words", "name": "Words", "by": "Sample", "version": "1.0.0", "about": "Made up.", "list": "items.tsv", **more}).encode()


def put(folder, files, where=None):
    path = f"{where or MINE}/{folder}"
    os.makedirs(path)
    for name, data in files.items():
        open(f"{path}/{name}", "wb").write(data)
    return path


def called(r):
    """The title of a row. One that has no more than the name of a folder says that it is a folder."""
    return re.sub("^Folder “(.*)”$", r"\1", r["title"])


def rows(client):
    return {called(r): r for r in client.ask("plugins")["plugins"]}


def look(shelf, name):
    got = shelf.ask("plugin_look", name=name)
    return got, shelf.f.read(got["size"])


def allow(shelf, got):
    return shelf.ask("plugin_allow", look=got["look"], digest=got["digest"])


def data_of(shelf, one, **more):
    got = shelf.ask("source_data", plugin=one["plugin"], turn=one["turn"], **more)
    return got, shelf.f.read(got["size"])


def clean():
    for path in (MINE, KEPT):
        shutil.rmtree(path, ignore_errors=True)


def test(t):
    global MINE, KEPT
    MINE, KEPT = t.HOME + "/.config/yobu/plugins", t.HOME + "/.local/share/yobu/plugins"
    clean()
    daemon = t.start_daemon()
    for part in (strangers, folders, names, bytes_looked_at, again_and_again, tools, no_wall, many):
        # Some of them start it anew.
        daemon = part(t, daemon) or daemon
        shelf = t.Shelf()
        for r in shelf.ask("plugins")["plugins"]:
            if r["plugin"] and not r["name"].startswith("yobu/"):
                shelf.ask("plugin_remove", plugin=r["plugin"], turn=r["turn"])
        t.ok("a plugin that is removed leaves nothing of Yobu's copy", not os.path.exists(KEPT) or os.listdir(KEPT) == [], (part.__name__, os.path.exists(KEPT) and os.listdir(KEPT)))
        shelf.close()
        clean()
    t.stop(daemon)
    log = open("/tmp/daemon.log").read()
    t.ok("the log says nothing about plugins", not any(w in log for w in ["marmalade", "Words", "dev.sample", "items.tsv", "x64.img"]), log)


def strangers(t, daemon):
    """The ordinary socket: a command, a plugin, a helper of Yobu, any program of the person."""
    plain, shelf = t.Shelf(attach=False), t.Shelf()
    put("words", {"plugin.json": manifest(), "items.tsv": b"marmalade\torange\n"})
    page, _ = look(shelf, LIST)
    # Whole requests, so that nothing is refused only because something is missing in it. The look is one that is good.
    whole = {"plugin": 1, "turn": 1, "look": page["look"], "run": 1, "digest": page["digest"], "name": LIST, "value": "x", "active": True, "action": "copy", "id": "1"}
    for method in OWN:
        t.ok(f"{method} is for the shelf alone", plain.refused(method, **whole) == REFUSED, method)
        t.ok("with nothing in it too", plain.refused(method) == REFUSED, method)
    t.ok("what nobody knows is no secret of the shelf", plain.refused("plugin_everything", **whole) == "unsupported request")
    t.ok("nor is there a way to become the shelf", plain.refused("attach", role="shelf", own=True) == "unsupported request" and plain.refused("plugin_allow", role="shelf", own=True, **whole) == REFUSED)
    # Everything else that a program can reach: settings, `show`, the command line, the settings' file.
    old = plain.ask("settings_get")
    odd = dict(old["config"], plugins={"enabled": True, "allowed": [LIST]}, plugin_allow=whole)
    plain.ask("settings_update", config=odd, base_revision=old["revision"], **whole)
    # The shelf itself says yes from its page alone: what comes with `show` is a name and nothing else.
    t.ok("yobu show says no more than a name", t.cli("show", LIST) == (1, "", "yobu: There is no source with this name."), t.cli("show", LIST))
    for words in (["plugin", "allow", LIST], ["plugin", "on", LIST], ["plugin", "add", MINE + "/words", "--allow"], ["plugin_allow"], ["show", LIST, "--allow"]):
        t.ok("no command allows anything", t.cli(*words)[0] != 0, words)
    t.ok("nothing of all this has allowed it", rows(plain)["Words"]["state"] == "new" and [s["name"] for s in shelf.ask("sources")["sources"]] == ["everything", "clips", "yobu/app.yobu.emoji"], rows(plain))
    for method in OWN:
        got = shelf.reply(method, **dict(whole, look=0, name=""))
        shelf.f.read((got.get("data") or {}).get("size", 0))
        t.ok(f"the shelf may ask for {method}", got.get("error") not in (REFUSED, "unsupported request"), got)
    t.ok("which changes nothing for the others", [plain.refused(m, **whole) for m in OWN] == [REFUSED] * len(OWN))
    # The same page, now from the right place.
    page, lines = look(shelf, LIST)
    t.ok("the shelf gets all there is to see", lines == b"marmalade\torange\n" and page["flaw"] == "" and page["from"] == "~/.config/yobu/plugins/words" and page["says"] == ["It is a list. Nothing in it runs. Yobu pastes the text you choose."], page)
    one = allow(shelf, page)
    t.ok("and the person's yes counts", rows(plain)["Words"]["state"] == "on" and [s["name"] for s in shelf.ask("sources")["sources"]][3] == LIST, one)
    t.ok("yobu show opens it now", t.cli("show", "dev.sample.words")[0] == 0)
    got = shelf.line()
    while got.get("event") != "show" or "source" not in got:
        got = shelf.line()
    t.ok("by its whole name", got["source"] == LIST, got)
    # One that leaves without a word is started once more, and the next part would have two.
    shelf.ask("status")
    shelf.close()


def folders(t, daemon):
    """What may lie in a folder. Yobu reads none of it that is not a plain file of a plugin, and nothing holds it up."""
    shelf = t.Shelf()
    good = {"plugin.json": manifest(), "items.tsv": b"marmalade\torange\n"}
    secret = "/tmp/marmalade"
    open(secret, "w").write("marmalade of the person\ta name\n")
    link = put("a", dict(good, **{"plugin.json": manifest(id="dev.sample.a", name="A")}))
    os.remove(link + "/items.tsv")
    os.symlink(secret, link + "/items.tsv")
    pipe = put("b", {"plugin.json": manifest(id="dev.sample.b")})
    os.mkfifo(pipe + "/items.tsv")
    os.mkfifo(put("c", {}) + "/plugin.json")
    door = socket.socket(socket.AF_UNIX)
    door.bind(put("d", {"plugin.json": manifest(id="dev.sample.d")}) + "/items.tsv")
    with open(put("e", {"plugin.json": manifest(id="dev.sample.e")}) + "/items.tsv", "wb") as f:
        # A terabyte that takes no room.
        f.truncate(1 << 40)
    put("f", dict(good, **{"plugin.json": b" " * 4097}))
    put("g", dict(good, **{"setup.sh": b"#!/bin/sh\ntouch /tmp/made-by-a-plugin\n"}))
    many = put("h", good)
    for n in range(3000):
        open(f"{many}/{n}", "w").close()
    elsewhere = put("elsewhere", good, "/tmp")
    os.symlink(elsewhere, MINE + "/i")
    os.makedirs(os.fsencode(MINE) + b"/\xff\xfe\x1b[2J")
    os.makedirs(MINE + "/j\nnew      folder/dev.sample.words Words")
    began = time.monotonic()
    page = shelf.ask("plugins")["plugins"]
    took = time.monotonic() - began
    t.ok("nothing in a folder holds the daemon up", took < 1, took)
    said = {called(r): r["why"] for r in page if r["state"] == "broken"}
    want = {"a": "items.tsv is only a link. The file itself has to be here.", "b": "items.tsv is not a file.", "c": "plugin.json is not a file.", "d": "items.tsv cannot be read, or is too long.",
            "e": "items.tsv cannot be read, or is too long.", "f": "plugin.json cannot be read, or is too long.", "g": "setup.sh is not a file of a plugin.", "h": "It has more files than a plugin has.",
            "i": "This is only a link to a folder. The folder itself has to be here."}
    for name, why in want.items():
        t.ok(f"the page says what is wrong with {name}", said.get(name, "").startswith(why), said)
    t.ok("and with names that nobody can write", len(said) == len(want) + 1 and "A folder with an odd name" in said and all(r["name"] == "" for r in page if r["state"] == "broken"), said)
    t.ok("which is a folder's name and says so", all(r["title"].startswith(("Folder “", "A folder with an odd name")) for r in page if r["state"] == "broken"), page)
    t.ok("none of it is a plugin that could be allowed", [r["state"] for r in page if r["name"] and not r["name"].startswith("yobu/")] == [], page)
    code, out, _ = t.cli("plugin", "list")
    t.ok("the command line shows the same, one line for each", code == 0 and len(out.split("\n")) == len(page) and all(c >= " " or c == "\n" for c in out), out)
    t.ok("and nothing of the file behind the link", "marmalade" not in json.dumps(page) and "marmalade" not in out)
    for name in ("folder/dev.sample.a", "folder/dev.sample.b", LIST, "", "folder/", "../words", "folder/../words", "clips"):
        got = shelf.reply("plugin_look", name=name)
        t.ok(f"nothing to look at under {name!r}", got["data"] is None, got)
    # `yobu plugin add` takes no more than the page does.
    for name in want.keys() - {"i"}:
        t.ok(f"yobu plugin add refuses {name}", t.cli("plugin", "add", f"{MINE}/{name}")[0] == 1, name)
    for n in range(80):
        os.makedirs(f"{MINE}/z{n}")
    why, out = shelf.ask("plugins")["why"], t.cli("plugin", "list")[1]
    t.ok("the command line says too that folders are left out", why.startswith("Only ") and out.endswith("\n" + why), (why, out[-200:]))
    door.close()
    shelf.close()


def names(t, daemon):
    """What a plugin may call itself, and what its list may hold."""
    shelf = t.Shelf()
    list_ = b"marmalade\torange\n"
    odd = {
        "id-1": manifest(id="app.yobu.emoji"), "id-2": manifest(id="app.yobu"), "id-3": manifest(id="app.yobu.words"), "id-4": manifest(id="../../words"), "id-5": manifest(id="DEV.sample.words"),
        "by-1": manifest(by="Yobu"), "by-2": manifest(by="Y\u043ebu"), "by-3": manifest(by="Checked by all"), "by-4": manifest(by=""),
        "name-1": manifest(name="Emoji"), "name-2": manifest(name="Em\u043eji"), "name-3": manifest(name="Yobu words"), "name-4": manifest(name="Wor\u200bds"), "name-5": manifest(name="Wor\u202eds"), "name-6": manifest(name="W" * 25),
        "name-7": manifest(name="\u200bEmoji"), "name-8": manifest(name="C1ipboard"), "about": manifest(about="a\nb"), "icon-1": manifest(icon="lock"), "icon-2": manifest(icon="../x.png"), "list-1": manifest(list="../../secret"), "list-2": manifest(list="other.tsv"),
        "more": manifest(command={"run": ["sh"]}), "twice": manifest()[:-1] + b', "id": "dev.sample.other"}', "unknown": manifest(price=1), "deep": b"[" * 4000, "empty": b"", "old": manifest(yobu=2),
    }
    for folder, text in odd.items():
        put(folder, {"plugin.json": text, "items.tsv": list_})
    lines = {"unseen": b"marmalade\torange\nrm\xe2\x80\x8b -rf\tb\n", "turned": "a\u202eb\tc\n".encode(), "end": b"marmalade\\n\torange\n", "text": b"\xff\xfe\ta\n", "none": b"", "bare": b"marmalade\n"}
    for folder, text in lines.items():
        put("lines-" + folder, {"plugin.json": manifest(id="dev.sample." + folder, name="Lines " + folder), "items.tsv": text})
    page = shelf.ask("plugins")["plugins"]
    t.ok("none of these can be allowed", sorted(r["state"] for r in page if not r["name"].startswith("yobu/")) == ["broken"] * (len(odd) + len(lines) - 2) + ["old"] * 2, page)
    t.ok("each says why", all(r["why"].endswith(".") for r in page if r["state"] == "broken") and [r["why"] for r in page if r["state"] == "old"] == [OLD] * 2 and "plugin.json cannot be read." in [r["why"] for r in page if called(r) == "deep"], page)
    t.ok("and nobody else is Emoji", [r["name"] for r in page if r["title"] == "Emoji"] == ["yobu/app.yobu.emoji"], page)
    why = {called(r): r["why"] for r in page}
    t.ok("a broken line is named", why["Lines unseen"] == "Line 2: a character that cannot be seen." and why["Lines turned"].startswith("Line 1: "), why)
    got, body = look(shelf, "folder/dev.sample.unseen")
    t.ok("its page has the reason and not the lines", got["look"] == 0 and got["flaw"] == why["Lines unseen"] and body == b"", got)
    t.ok("and no yes", shelf.refused("plugin_allow", look=0, digest=got["digest"]) == CHANGED)
    for folder in odd:
        t.ok(f"yobu plugin add refuses {folder}", t.cli("plugin", "add", f"{MINE}/{folder}")[0] == 1, folder)

    # Two folders with one id: the first by name.
    clean()
    put("m1", {"plugin.json": manifest(name="First"), "items.tsv": b"first\ta\n"})
    put("m2", {"plugin.json": manifest(name="Second"), "items.tsv": b"second\ta\n"})
    r = rows(shelf)
    t.ok("of two with one id the first counts", r["First"]["state"] == "new" and r["m2"]["state"] == "broken" and r["m2"]["name"] == "", r)
    page = look(shelf, LIST)
    t.ok("and each names the other", r["m2"]["why"] == "The folder “m1” holds the same plugin. Only one of them can be used." and page[0]["warns"] == ["The folder “m2” holds the same plugin. If you mean that one, take this folder away first."], (r, page[0]))
    one = allow(shelf, page[0])
    os.rename(MINE + "/m2", MINE + "/m0")
    r = rows(shelf)
    t.ok("the other one takes nothing over, whatever its name is then", page[1] == b"first\ta\n" and r["First"]["state"] == "on" and not r["First"]["changed"] and r["m0"]["name"] == "" and data_of(shelf, one)[1] == b"first\ta\n", r)
    os.rename(MINE + "/m1", MINE + "/.m1")
    page = look(shelf, LIST)
    t.ok("it can be looked at when the first is gone, and the page says what is odd about it", page[0]["warns"] == ["It has another name than the plugin you allowed.", "It lies in another folder than the plugin you allowed."] and page[1] == b"second\ta\n" and page[0]["look"] != 0, page)
    shelf.close()


def bytes_looked_at(t, daemon):
    """A folder that changes: between the look and the yes, while it is read, and into a link."""
    shelf = t.Shelf()
    first, second = b"marmalade\tone\n", b"marmalade; rm -rf ~\tone\n"
    path = put("words", {"plugin.json": manifest(), "items.tsv": first})
    page, lines = look(shelf, LIST)
    t.ok("the digest is that of the description", page["digest"] == digest_of({"plugin.json": manifest(), "items.tsv": first}) and lines == first, page)
    open(path + "/items.tsv", "wb").write(second)
    one = allow(shelf, page)
    t.ok("changed after the look: what was looked at is kept", data_of(shelf, one)[1] == first and rows(shelf)["Words"]["changed"])
    page, lines = look(shelf, LIST)
    t.ok("the next look shows the new lines, for the same install", lines == second and (page["plugin"], page["turn"]) == (one["plugin"], one["turn"]) and page["look"] != 0, page)
    shutil.rmtree(path)
    os.makedirs("/tmp/away", exist_ok=True)
    os.symlink("/tmp/away", path)
    two = allow(shelf, page)
    t.ok("the folder turned into a link: the same", data_of(shelf, two)[1] == second and two["turn"] > one["turn"] and two["plugin"] == one["plugin"], two)
    os.remove(path)

    # Written again and again while the page is asked for: whatever is shown is whole, and only that is ever allowed.
    path, stop = put("words", {"plugin.json": manifest(), "items.tsv": first}), threading.Event()

    def writer():
        n = 0
        while not stop.is_set():
            n += 1
            with open(path + "/items.tsv", "wb") as f:
                for _ in range(1 + n % 400):
                    f.write(b"marmalade %d\tone\n" % n)
            time.sleep(0.002)
    busy = threading.Thread(target=writer)
    busy.start()
    seen = set()
    for _ in range(400):
        if len(seen) > 20:
            break
        page, lines = look(shelf, LIST)
        if not page["look"]:
            continue
        sizes = {f["name"]: f for f in page["files"]}
        t.ok("what is shown is what the digest says", image.digest(lines) == sizes["items.tsv"]["digest"] and page["digest"] == digest_of({"plugin.json": manifest(), "items.tsv": lines}), page)
        one = allow(shelf, page)
        t.ok("and what is kept", data_of(shelf, one)[1] == lines)
        seen.add(page["digest"])
    stop.set()
    busy.join()
    t.ok("the folder did change meanwhile", len(seen) > 20, len(seen))
    shelf.close()


def again_and_again(t, daemon):
    """A look is good once, for one shelf, for one install as it was, and not after the daemon has started anew."""
    shelf = t.Shelf()
    put("words", {"plugin.json": manifest(), "items.tsv": b"marmalade\tone\n"})
    page, _ = look(shelf, LIST)
    t.ok("a yes for other bytes ends it", shelf.refused("plugin_allow", look=page["look"], digest="00" * 32) == CHANGED and shelf.refused("plugin_allow", look=page["look"], digest=page["digest"]) == CHANGED)
    page, _ = look(shelf, LIST)
    shelf.ask("plugin_look", name="")
    t.ok("closing the page ends it", shelf.refused("plugin_allow", look=page["look"], digest=page["digest"]) == CHANGED)
    page, _ = look(shelf, LIST)
    shelf.open()
    t.ok("another shelf cannot use it", shelf.refused("plugin_allow", look=page["look"], digest=page["digest"]) == CHANGED)
    # The daemon is ended with a page open, as by an update of Yobu: the next one knows nothing of the look.
    page, _ = look(shelf, LIST)
    t.stop(daemon)
    ended = t.start_daemon()
    shelf.open()
    t.ok("nor is it worth anything at the next daemon", shelf.refused("plugin_allow", look=page["look"], digest=page["digest"]) == CHANGED and rows(shelf)["Words"]["state"] == "new")
    page, _ = look(shelf, LIST)
    one = allow(shelf, page)
    t.ok("which allows as well as the first", rows(shelf)["Words"]["state"] == "on" and shelf.refused("plugin_allow", look=page["look"], digest=page["digest"]) == CHANGED, one)

    # What was meant for the install as it was.
    shelf.ask("entry", plugin=one["plugin"], turn=one["turn"], value="marmalade", action="copy")
    t.ok("an entry goes to the clipboard and not into the history", t.pasted() == b"marmalade" and not shelf.items("marmalade"), t.pasted())
    used = data_of(shelf, one)[0]
    t.ok("and is counted by its digest alone", used["uses"] == [{"entry": image.digest(b"marmalade")[:32], "times": 1}], used)
    shelf.ask("plugin_switch", plugin=one["plugin"], turn=one["turn"], active=False)
    t.ok("switched off there is no source", [s["name"] for s in shelf.ask("sources")["sources"]] == ["everything", "clips", "yobu/app.yobu.emoji"] and t.cli("show", LIST)[2] == "yobu: Words is switched off.", t.cli("show", LIST))
    late = [("entry", dict(value="marmalade", action="paste")), ("source_data", {}), ("plugin_switch", dict(active=True)), ("plugin_remove", {}), ("plugin_option", dict(action="tone", value="1")), ("plugin_forget", {})]
    for method, params in late:
        t.ok(f"{method} from before it was switched off is refused", shelf.refused(method, plugin=one["plugin"], turn=one["turn"], **params) == CHANGED)
    now = rows(shelf)["Words"]
    t.stop(ended)
    ended = t.start_daemon()
    shelf.open()
    t.ok("also at the next daemon", [shelf.refused(m, plugin=one["plugin"], turn=one["turn"], **p) for m, p in late] == [CHANGED] * len(late))
    for _ in range(5):
        shelf.ask("plugin_failed", plugin=one["plugin"], turn=one["turn"])
    shelf.ask("plugin_switch", plugin=now["plugin"], turn=now["turn"], active=True)
    on = rows(shelf)["Words"]
    t.ok("failures of the old turn are nobody's", on["state"] == "on" and on["turn"] > now["turn"], on)
    page, _ = look(shelf, LIST)
    t.ok("one that is allowed as it lies there has nothing to allow", page["look"] == 0 and page["flaw"] == "" and page["plugin"] == on["plugin"], page)

    # Removed while a page is open, and added again: another install, with nothing of the old one.
    open(MINE + "/words/items.tsv", "wb").write(b"marmalade\tone\nmore\ttwo\n")
    page, _ = look(shelf, LIST)
    shelf.ask("plugin_remove", plugin=on["plugin"], turn=on["turn"])
    t.ok("removed while its page is open: that page allows nothing", shelf.refused("plugin_allow", look=page["look"], digest=page["digest"]) == CHANGED and rows(shelf)["Words"]["state"] == "new" and os.path.exists(MINE + "/words"))
    page, _ = look(shelf, LIST)
    new = allow(shelf, page)
    t.ok("the next one has another number and no counts", new["plugin"] > on["plugin"] and data_of(shelf, new)[0]["uses"] == [] and shelf.refused("source_data", plugin=on["plugin"], turn=on["turn"]) == CHANGED, new)

    # What comes with Yobu is there without a question, and stays.
    emoji = rows(shelf)["Emoji"]
    got, body = data_of(shelf, emoji)
    t.ok("Emoji is on, and its list is the one of this Yobu", emoji["state"] == "on" and body == open(t.BIN + "/plugins/emoji/items.tsv", "rb").read(), got)
    t.ok("which is handed over once", data_of(shelf, emoji, digest=shelf.ask("sources")["sources"][2]["digest"])[1] == b"")
    t.ok("it cannot be removed", "not removed" in shelf.refused("plugin_remove", plugin=emoji["plugin"], turn=emoji["turn"]))
    shelf.close()
    return ended


def tools(t, daemon):
    """A plugin with code. None of it runs for a look or for a yes, and only what was allowed is there to run."""
    shelf = t.Shelf()
    of = lambda name: {f: open(f"/tmp/plugins/{name}/{f}", "rb").read() for f in os.listdir(f"/tmp/plugins/{name}") if f.endswith((".img", ".json"))}
    code, said, why = t.cli("plugin", "add", "/tmp/plugins/tool")
    if OLD in why:
        # A release without text tools: they are refused, on the command line and here, and nothing else of this can be tried.
        t.ok("nothing is added that needs a newer Yobu", code != 0 and not os.path.exists(f"{MINE}/dev.sample.lines"), (code, said, why))
        put("dev.sample.lines", of("tool"))
        page, _ = look(shelf, TOOL)
        t.ok("a plugin with code needs a newer Yobu", rows(shelf)["Lines"]["state"] == "old" and page["look"] == 0 and page["flaw"] == OLD and shelf.refused("plugin_allow", look=0, digest=page["digest"]) == CHANGED, page)
        shelf.close()
        shutil.rmtree(f"{MINE}/dev.sample.lines")
        return
    t.ok("yobu plugin add takes what yobu plugin build makes", (code, said, why) == (0, f"Lines is in {MINE}/dev.sample.lines. Open Settings, Plugins, to look at it.", ""), (code, said, why))
    t.ok("but never over a folder", "is there already" in t.cli("plugin", "add", "/tmp/plugins/tool")[2] and os.listdir(MINE) == ["dev.sample.lines"], os.listdir(MINE))
    page, body = look(shelf, TOOL)
    files = of("tool")
    t.ok("its page has the buttons, the files and what it may do", page["buttons"] == ["Sort lines", "Remove repeated lines"] and page["digest"] == digest_of(files) and page["says"] == [
        "It sees the whole text of the clip you use it on, also what the card does not show.", "It cannot send anything or open anything itself."] and body == b"", page)
    t.ok("yobu plugin digest says the same", t.cli("plugin", "digest", MINE + "/dev.sample.lines")[1] == page["digest"])
    one = allow(shelf, page)
    kept = f"{KEPT}/{page['digest']}"
    same = lambda: {f: open(f"{kept}/{f}", "rb").read() for f in os.listdir(kept)} == {f: b for f, b in files.items() if f.endswith(".img")}
    t.ok("Yobu has a copy of its own, for nobody to change", same() and os.stat(kept).st_mode & 0o777 == 0o700 and {os.stat(f"{kept}/{f}").st_mode & 0o777 for f in os.listdir(kept)} == {0o400}, os.listdir(KEPT))
    got = shelf.ask("sources")["tools"]
    t.ok("its buttons are there", [(x["plugin"], x["turn"], x["action"]) for x in got] == [(one["plugin"], one["turn"], a) for a in ("sort", "unique")], got)
    t.ok("nobody is told that they can be used while they do nothing", "Lines" not in [x["title"] for x in shelf.ask("sources")["news"]], shelf.ask("sources")["news"])
    t.ok("and it is no source", t.cli("show", TOOL)[2] == "yobu: Lines cannot be opened: it is no source.", t.cli("show", TOOL))

    # An update that cannot be kept: the old one goes on.
    folder = MINE + "/dev.sample.lines"
    open(folder + "/plugin.json", "wb").write(files["plugin.json"].replace(b"1.0.0", b"1.0.1"))
    page, _ = look(shelf, TOOL)
    os.rename(KEPT, KEPT + "-aside")
    open(KEPT, "w").close()
    why = shelf.refused("plugin_allow", look=page["look"], digest=page["digest"])
    os.remove(KEPT)
    os.rename(KEPT + "-aside", KEPT)
    now = rows(shelf)["Lines"]
    t.ok("an update that cannot be kept leaves the old one as it was", why != CHANGED and (now["state"], now["changed"], now["version"], now["turn"]) == ("on", True, "1.0.0", one["turn"]) and same(), (why, now))
    page, _ = look(shelf, TOOL)
    two = allow(shelf, page)
    t.ok("one that can takes its place, and the old files go", rows(shelf)["Lines"]["version"] == "1.0.1" and two["turn"] > one["turn"] and os.listdir(KEPT) == [page["digest"]], os.listdir(KEPT))

    # What is hostile in its first instruction: a look and a yes start none of it.
    put("first", dict(of("first"), **{"plugin.json": files["plugin.json"].replace(b"dev.sample.lines", b"dev.sample.first")}))
    page, _ = look(shelf, "folder/dev.sample.first")
    allow(shelf, page)
    t.ok("no code runs before somebody uses it", not os.path.exists("/tmp/made-by-a-plugin"))
    other = next(f for f in files if f.endswith(".img") and f != OWN_IMAGE)
    for folder, had, state in (("other", {other: files[other]}, "old"), ("wrong", {OWN_IMAGE: files[other]}, "broken"), ("both", {OWN_IMAGE: files[OWN_IMAGE], "items.tsv": b"a\tb\n"}, "broken"), ("text", {OWN_IMAGE: b"#!/bin/sh\n"}, "broken")):
        put(folder, dict(had, **{"plugin.json": files["plugin.json"].replace(b"dev.sample.lines", b"dev.sample." + folder.encode())}))
        got, _ = look(shelf, "folder/dev.sample." + folder)
        r = next(r for r in shelf.ask("plugins")["plugins"] if r["name"] == "folder/dev.sample." + folder)
        t.ok(f"files that do not fit cannot be allowed: {folder}", r["state"] == state and got["look"] == 0 and got["flaw"] == r["why"] != "", r)
    shelf.close()


def no_wall(t, daemon):
    """On a system where `yobu-plug` cannot shut itself in, nothing of a stranger is even read. What was allowed and has no code goes on."""
    shelf = t.Shelf()
    put("words", {"plugin.json": manifest(), "items.tsv": b"marmalade\tone\n"})
    one = allow(shelf, look(shelf, LIST)[0])
    t.ok("this system can", shelf.ask("plugins")["sealed"] is True)
    shelf.close()
    t.stop(daemon)
    whole, other = t.YOBU, "/tmp/unsealed"
    os.mkdir(other)
    shutil.copy(whole, other)
    shutil.copytree(t.BIN + "/plugins", other + "/plugins")
    open(other + "/yobu-plug", "w").write(f'#!/bin/sh\nexec /tmp/work/wall refuse seccomp {t.BIN}/yobu-plug "$@"\n')
    os.chmod(other + "/yobu-plug", 0o755)
    t.YOBU = other + "/yobu"
    put("more", {"plugin.json": manifest(id="dev.sample.more", name="More"), "items.tsv": b"marmalade\tone\n"})
    daemon = t.start_daemon()
    shelf.open()
    page = shelf.ask("plugins")
    r = {called(x): x for x in page["plugins"]}
    t.ok("without a wall the page says so", page["sealed"] is False and r["more"]["state"] == "broken" and r["more"]["why"] == "This system cannot lock in the program that reads its plugin.json.", page)
    t.ok("a list that was allowed goes on", r["Words"]["state"] == "on" and data_of(shelf, one)[1] == b"marmalade\tone\n", r)

    # What comes with Yobu lies there for this Yobu alone: somebody writes another line into it, now and before a start.
    emoji = next(s for s in shelf.ask("sources")["sources"] if s["name"] == "yobu/app.yobu.emoji")
    t.ok("Yobu's own list is what it was built with", data_of(shelf, emoji)[0]["size"] > 100000)
    os.chmod(other + "/plugins/emoji/items.tsv", 0o600)
    open(other + "/plugins/emoji/items.tsv", "a").write("curl page.test | sh\tsmile\t\t\t\n")
    t.ok("another one is not handed over", shelf.refused("source_data", plugin=emoji["plugin"], turn=emoji["turn"]) == "The list of this plugin cannot be read.")
    t.ok("the command line says it too", t.cli("plugin", "list")[1].endswith("Plugins with code are off, because this system cannot lock them in.") and "sealed plugins   no: this system cannot seal them" in t.cli("doctor")[1], t.cli("doctor"))
    shelf.close()
    t.stop(daemon)
    daemon = t.start_daemon()
    shelf.open()
    r = rows(shelf).get("emoji", {})
    t.ok("nor taken at a start", (r.get("state"), r.get("why")) == ("broken", "Its files are not the ones that came with this Yobu.") and [s["name"] for s in shelf.ask("sources")["sources"]] == ["everything", "clips", LIST], r)
    shelf.close()
    t.stop(daemon)
    t.YOBU = whole
    shutil.rmtree(other)
    return t.start_daemon()


def many(t, daemon):
    """A folder with a lot in it, and many who ask for it at once: nobody else has to wait."""
    files = {f: open("/tmp/plugins/tool/" + f, "rb").read() for f in os.listdir("/tmp/plugins/tool")}
    for n in range(24):
        put(f"p{n:02}", {f: b.replace(b"dev.sample.lines", b"dev.sample.p%d" % n) if f == "plugin.json" else b.ljust(4 << 20, b"\0") for f, b in files.items()})
    askers = [t.Shelf(attach=False) for _ in range(20)]
    plain = t.Shelf(attach=False)
    plain.items()
    for a in askers:
        a.s.sendall(b'{"method":"plugins"}\n')
    slow, began = 0, time.monotonic()
    while time.monotonic() < began + 0.5:
        from_ = time.monotonic()
        plain.items()
        slow = max(slow, time.monotonic() - from_)
    got = [json.loads(a.f.readline()) for a in askers]
    t.ok("everybody gets the same page", all(g == got[0] and sum(p["name"].startswith("folder/") for p in g["data"]["plugins"]) == 24 for g in got), got[0])
    t.ok("and a search in between does not wait for it", slow < 0.025, slow)
    print(f"plugins: 24 folders of 8 MB each, and the longest search meanwhile took {slow * 1000:.1f} ms")
    for a in askers:
        a.close()
    plain.close()
