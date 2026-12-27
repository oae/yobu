"""Who may ask for what about plugins. `t` is e2e.py with its helpers."""

# What `own_request` in own.blood has. For all of it a person has clicked or pressed a key on what Yobu drew.
OWN = ["sources", "source_data", "entry", "plugin_look", "plugin_allow", "plugin_switch", "plugin_remove", "plugin_told", "plugin_option", "plugin_forget",
       "plugin_failed", "host_forget", "run", "run_result", "run_end"]
REFUSED = "Only Yobu's own window may do this."


def test(t):
    daemon = t.start_daemon()
    plain = t.Shelf(attach=False)
    # Whole requests, so that nothing is refused only because something is missing in it.
    whole = {"plugin": 1, "turn": 1, "look": 1, "run": 1, "digest": "00" * 32, "name": "json-tools", "value": "x", "active": True, "action": "copy", "id": "1"}
    for method in OWN:
        t.ok(f"{method} is for the shelf alone", plain.refused(method, **whole) == REFUSED, method)
        t.ok("with nothing in it too", plain.refused(method) == REFUSED, method)
    t.ok("what nobody knows is no secret of the shelf", plain.refused("plugin_everything", **whole) == "unsupported request")
    shelf = t.Shelf()
    for method in OWN:
        got = shelf.reply(method, **whole)
        t.ok(f"the shelf may ask for {method}", got.get("error") not in (REFUSED, "unsupported request"), got)
    t.ok("which changes nothing for the others", [plain.refused(m, **whole) for m in OWN] == [REFUSED] * len(OWN))
    t.stop(daemon)
