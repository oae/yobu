"""`yobu smooth`: the shelf counts while the command waits. `t` is e2e.py with its helpers."""
import json, subprocess, time


def test(t):
    daemon = t.start_daemon()
    shelf = t.Shelf()
    p = subprocess.Popen([t.YOBU, "smooth", "--seconds", "5"], stdout=subprocess.PIPE, text=True)
    shelf.event("smooth")
    shelf.event("leave")
    began = time.monotonic_ns()
    t.cli("show")
    line = json.loads(shelf.f.readline())
    t.ok("an opening says when it was asked for", line["event"] == "show" and began <= line["at"] <= time.monotonic_ns(), (began, line))
    shelf.event("smooth_end")
    plain = t.Shelf(attach=False)
    plain.refused("smooth", action="said", value="from anybody")
    shelf.ask("smooth", action="said", value="Yobu, made up\n12 pictures")
    said = p.communicate(timeout=5)[0]
    t.ok("the command prints what the shelf has said", p.returncode == 0 and "Yobu, made up\n12 pictures\n" in said, said)
    t.ok("and has put it on the clipboard", t.pasted() == b"Yobu, made up\n12 pictures", t.pasted())
    time.sleep(0.2)
    t.ok("which is no clip", not shelf.items("pictures"), shelf.items("pictures"))
    t.cli("show")
    t.ok("nothing is counted any more", "at" not in json.loads(shelf.f.readline()))
    t.ok("a senseless time is refused", t.cli("smooth", "--seconds", "1")[0] == 1)
    t.stop(daemon)
