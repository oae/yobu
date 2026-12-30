"""A clip that somebody hides, and shows again. `t` is e2e.py."""


def test(t):
    daemon = t.start_daemon()
    shelf = t.Shelf()
    before = {i["id"] for i in shelf.items(limit=1000)}
    t.copy(b"a lantern on the pier")
    note = t.until("a clip to hide", lambda: next((i for i in shelf.items(limit=1000) if i["id"] not in before), None))
    now = lambda: next(i for i in shelf.items(limit=1000) if i["id"] == note["id"])
    t.ok("nobody hides it by itself", not note["sensitive"] and "away" not in note["metadata"] and shelf.items("lantern"), note)
    shelf.act(note["id"], "hide")
    t.ok("a clip is hidden by hand", now()["sensitive"] and now()["metadata"].get("away") and not shelf.items("lantern"), now())
    t.ok("the command line covers it as well", "lantern" not in t.cli("query", "")[1])
    shelf.act(note["id"], "copy")
    t.ok("it can be used", t.pasted() == b"a lantern on the pier" and t.KEEP_OUT in t.offered(), t.offered())
    t.stop(daemon)
    daemon = t.start_daemon()
    shelf = t.Shelf()
    t.ok("another daemon covers it too", now()["sensitive"] and now()["metadata"].get("away"), now())
    shelf.act(note["id"], "unhide")
    t.until("and it is shown for good", lambda: not now()["sensitive"] and shelf.items("lantern"))
    shelf.refused("action", id=note["id"], action="unhide")
    shelf.act(note["id"], "delete")
    t.stop(daemon)
