"""The clipboard as one source of several, which can be switched off. `t` is e2e.py with its helpers."""
import os, subprocess, time

OFF = "The clipboard is switched off."
UNREAD = "config.toml cannot be read, so nothing is copied: "


def switch(on):
    """In the file, as somebody who edits it does."""
    write(f"[clipboard]\nenabled = {'true' if on else 'false'}\n[providers.url_preview]\nnetwork = true\n")


def write(text):
    open("/tmp/config.toml", "w").write(text)
    os.replace("/tmp/config.toml", CONFIG)


def asked(t, data, *how):
    """Copies with a program that stays and writes down what it hears: how often somebody asked for what it has."""
    p = subprocess.Popen(["wl-copy", "--foreground", *how], stdin=subprocess.PIPE, stderr=open("/tmp/asked", "w"), env=dict(os.environ, WAYLAND_DEBUG="1"))
    p.stdin.write(data)
    p.stdin.close()
    t.until("it is on the clipboard", lambda: ".set_selection(" in open("/tmp/asked").read())
    time.sleep(0.15)
    return p, open("/tmp/asked").read().count(".send(")


def unasked(t, when):
    """Nobody asks for a byte of a copy, whatever it is. The last one stays on the clipboard."""
    for data, *how in [(t.written("a lantern in a picture"), "--type", "image/png"), (b"file:///tmp/files/a.png\r\n", "--type", "text/uri-list"), (b"a lantern far out",)]:
        p, times = asked(t, data, *how)
        t.ok(f"{when} nothing is asked for", times == 0, times)
        if how:
            p.terminate()
            p.wait()
    return p


def taken(t, shelf):
    copied, times = asked(t, b"a lantern once more")
    t.ok("the next copy is read", times == 1, times)
    t.until("and is in the history", lambda: shelf.items(limit=1, query="lantern once more"))
    copied.terminate()


def test(t):
    global CONFIG
    CONFIG = t.CONFIG
    was = open(CONFIG).read()
    switched_off(t)
    locked(t)
    unreadable(t, was)
    open(CONFIG, "w").write(was)


def switched_off(t):
    daemon = t.start_daemon()
    shelf, plain = t.Shelf(), t.Shelf(attach=False)
    t.copy("a lantern on the pier")
    clip = t.until("a clip from before the switch", lambda: shelf.items("lantern"))[0]["id"]
    t.ok("the clipboard is on by itself", shelf.ask("status")["clipboard"] is True)
    got = shelf.ask("query"), plain.ask("query")
    t.ok("the shelf alone is told which kinds there are", got[0]["has"] == ["favorite", "text"] and "has" not in got[1], (got[0].get("has"), got[1].get("has")))

    switch(False)
    t.ok("status knows it before anybody asks for a clip", shelf.ask("status")["clipboard"] is False)
    of_clips = [("query", {}), ("payload", {"id": clip}), ("url_source", {"id": clip}), ("vision_details", {"id": clip}), ("vision_command", {"action": "reindex"}),
                ("vision_command", {"action": "clear", "id": clip}), ("theme_add", {"id": clip})] + [("action", {"id": clip, "action": a}) for a in ["copy", "paste", "open", "favorite"]]
    for who in (shelf, plain):
        for method, params in of_clips:
            t.ok(f"no clip is had with {method} while it is off", who.refused(method, **params) == OFF, params)
        t.ok("and there is no work on one", who.ask("job_next") is None)
    t.ok("yobu query says why", t.cli("query") == (1, "", "yobu: " + OFF), t.cli("query"))
    now = shelf.ask("status")
    t.ok("status says it, and that the clips are kept", now["clipboard"] is False and now["items"] == 2, now)
    shelf.event("sources")
    copied = unasked(t, "while it is off")
    t.ok("nor kept", shelf.ask("status")["items"] == 2, shelf.ask("status"))
    # One that waits for its last seconds of Undo must not come back.
    shelf.act(clip, "delete")
    t.ok("deleting works", shelf.ask("status")["items"] == 1)

    switch(True)
    t.ok("switched on again the rest is there", [i["title"] for i in shelf.items()] == ["My needle"], shelf.items())
    shelf.event("sources")
    time.sleep(0.15)
    t.ok("and what is on the clipboard then is not taken", open("/tmp/asked").read().count(".send(") == 0 and len(shelf.items()) == 1, shelf.items())
    copied.terminate()
    taken(t, shelf)
    shelf.act(shelf.items("lantern")[0]["id"], "delete")

    # The lens is at work on a picture: it goes at once, and starts again with the same one.
    t.copy(t.written("a paraffin lantern"), "image/png")
    t.until("the lens has work", t.lens_state)
    switch(False)
    link = subprocess.run([t.BIN + "/yobu-link"], input="https://page.test/a?b=1\n", capture_output=True, text=True)
    t.ok("no page is looked up, though that is allowed", link.returncode == 1 and '"disabled"' in link.stdout, link)
    t.ok("status is asked", shelf.ask("status")["vision"]["queued"] + shelf.ask("status")["vision"]["running"] == 1, shelf.ask("status"))
    t.until("the lens is gone", lambda: not t.lens_state(), 0.5)
    switch(True)
    picture = t.until("the picture is looked at after all", lambda: shelf.items("ocr:paraffin"))
    shelf.act(picture[0]["id"], "delete")
    t.stop(daemon)


def lock(t):
    """The keyring is as after a login: locked, and not even there."""
    subprocess.run(["pkill", "-f", "gnome-keyring-daemon"], check=True)
    t.until("the keyring is gone", lambda: t.keyring("lookup") == b"")
    t.EXPECTED.append(("yobu: warning: Secret Service unavailable; clipboard history is memory-only (no Secret Service is running)", 1))


def locked(t):
    """The switch does not stand in what the keyring guards."""
    lock(t)
    switch(False)
    daemon = t.start_daemon()
    shelf = t.Shelf()
    unasked(t, "before the keyring is there").terminate()
    now = shelf.ask("status")
    t.ok("it is off before the history can be read", shelf.refused("query") == OFF and now["memoryOnly"] and now["items"] == 0, now)
    t.start_keyring()
    unasked(t, "when it is").terminate()
    now = shelf.ask("status")
    t.ok("the history has what it had", now["items"] == 1 and not now["memoryOnly"], now)
    t.stop(daemon)

    # What was copied meanwhile is forgotten when it is switched off before the history can be opened.
    lock(t)
    switch(True)
    daemon = t.start_daemon()
    shelf = t.Shelf()
    t.copy("a lantern in memory")
    t.until("a clip in memory", lambda: shelf.items("lantern"))
    switch(False)
    t.ok("the clipboard is switched off", shelf.ask("status")["clipboard"] is False)
    t.start_keyring()
    t.ok("nothing is taken over", shelf.ask("status")["items"] == 1, shelf.ask("status"))
    switch(True)
    t.ok("and it does not come back", [i["title"] for i in shelf.items()] == ["My needle"], shelf.items())
    t.stop(daemon)

    # Favourites that were put in an order before it could be opened keep it.
    lock(t)
    daemon = t.start_daemon()
    shelf = t.Shelf()
    ids = []
    for name in ("first", "second", "third"):
        t.copy(f"the {name} lantern")
        ids.append(t.until("a clip in memory", lambda: shelf.items(name))[0]["id"])
        shelf.act(ids[-1], "favorite")
    shelf.act(ids[1], "place", value="")
    order = ["the second lantern", "the third lantern", "the first lantern"]
    t.ok("they are in their order", [i["title"] for i in shelf.items() if i["favorite"]] == order, shelf.items())
    t.start_keyring()
    stars = lambda: [i["title"] for i in shelf.items() if i["favorite"]]
    t.until("they are in the file", lambda: not shelf.ask("status")["memoryOnly"])
    t.ok("and in the file as well, before the older one there", stars() == order + ["My needle"], stars())
    for i in shelf.items("lantern"):
        shelf.act(i["id"], "delete")
    t.stop(daemon)


def unreadable(t, was):
    """Nobody knows whether copies are wanted when config.toml cannot be read."""
    def says(shelf, why):
        t.ok("Yobu says why nothing is copied", shelf.ask("status")["warning"] == shelf.ask("query")["warning"] == UNREAD + why, shelf.ask("status"))
        t.ok("the clips that there are can be used", [i["title"] for i in shelf.items()] == ["My needle"], shelf.items())
        t.EXPECTED.append(("yobu: warning: " + UNREAD + why, 1))

    write(was)
    os.chmod(CONFIG, 0)
    daemon = t.start_daemon()
    shelf = t.Shelf()
    unasked(t, "with a file that may not be read").terminate()
    says(shelf, "unable to read config.toml")
    os.chmod(CONFIG, 0o600)
    taken(t, shelf)
    t.ok("and it is all right again", shelf.ask("status")["warning"] is None, shelf.ask("status"))
    shelf.act(shelf.items("lantern")[0]["id"], "delete")

    write("[clipboard\nenabled = false\n")
    unasked(t, "after a broken edit").terminate()
    says(shelf, "config.toml is not valid TOML")
    t.stop(daemon)
    daemon = t.start_daemon()
    shelf = t.Shelf()
    unasked(t, "with a broken file at the start").terminate()
    says(shelf, "config.toml is not valid TOML")
    t.stop(daemon)
