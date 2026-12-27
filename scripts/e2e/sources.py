"""The clipboard as one source of several, which can be switched off. `t` is e2e.py with its helpers."""
import os

OFF = "The clipboard is switched off."


def switch(on):
    """In the file, as somebody who edits it does."""
    text = f"[clipboard]\nenabled = {'true' if on else 'false'}\n"
    open("/tmp/config.toml", "w").write(text)
    os.replace("/tmp/config.toml", CONFIG)


def test(t):
    global CONFIG
    CONFIG = t.CONFIG
    was = open(CONFIG).read()
    daemon = t.start_daemon()
    shelf, plain = t.Shelf(), t.Shelf(attach=False)
    t.copy("a lantern on the pier")
    clip = t.until("a clip from before the switch", lambda: shelf.items("lantern"))[0]["id"]
    t.ok("the clipboard is on by itself", shelf.ask("status")["clipboard"] is True)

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
    # One that waits for its last seconds of Undo must not come back.
    shelf.act(clip, "delete")
    t.ok("deleting works", shelf.ask("status")["items"] == 1)

    switch(True)
    t.ok("switched on again the rest is there", [i["title"] for i in shelf.items()] == ["My needle"], shelf.items())
    open(CONFIG, "w").write(was)
    t.stop(daemon)
