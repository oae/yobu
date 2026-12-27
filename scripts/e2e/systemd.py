"""How the daemon starts the shelf: a stand-in for the systemd of the person. `t` is e2e.py with its helpers."""
import os, socket, threading, time

NAME = "org.freedesktop.systemd1"


def dial(path):
    """An ordinary connection to the daemon, as every command has one."""
    s = socket.socket(socket.AF_UNIX)
    s.connect(path)
    return s


def channel(path):
    """The shelf's own connection. The daemon hands none out yet: it is an ordinary one that says so in `greet`."""
    return dial(path)


def greet(shelf):
    """What the shelf says and hears first on it."""
    shelf.ask("attach", role="shelf")


class Systemd:
    """Takes `StartUnit` and writes down what is asked for. `well`: whether a start succeeds."""

    def __init__(self, t):
        from gi.repository import Gio, GLib
        self.asked, self.well, up = [], True, threading.Event()
        node = Gio.DBusNodeInfo.new_for_xml(f"""<node><interface name="{NAME}.Manager"><method name="StartUnit"><arg type="s" direction="in"/>
            <arg type="s" direction="in"/><arg type="o" direction="out"/></method></interface></node>""")
        self.bus = Gio.DBusConnection.new_for_address_sync(os.environ["DBUS_SESSION_BUS_ADDRESS"], Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)

        def answer(_bus, _sender, _path, _iface, _method, what, call):
            self.asked.append(what.unpack())
            if self.well:
                call.return_value(GLib.Variant("(o)", ("/org/freedesktop/systemd1/job/1",)))
            else:
                call.return_dbus_error(NAME + ".NoSuchUnit", "made up")

        def serve():
            here = GLib.MainContext()
            here.push_thread_default()
            self.bus.register_object("/org/freedesktop/systemd1", node.interfaces[0], answer, None, None)
            self.bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName", GLib.Variant("(su)", (NAME, 0)), None, 0, -1)
            up.set()
            GLib.MainLoop.new(here, False).run()
        threading.Thread(target=serve, daemon=True).start()
        t.ok("a systemd is there", up.wait(5))

    def leave(self):
        self.bus.close_sync(None)


def test(t):
    daemon = t.start_daemon()
    late = "yobu: Yobu UI did not accept the command"
    t.ok("without systemd no shelf can be started", t.cli("show") == (1, "", late), t.cli("show"))
    t.ok("hiding one that is not there is fine", t.cli("hide")[0] == 0)
    systemd = Systemd(t)
    for name in ["show", "toggle", "settings"]:
        t.ok(f"yobu {name} has a shelf started", t.cli(name)[0] == 0 and systemd.asked == [("yobu-ui.service", "replace")], systemd.asked)
        shelf = t.Shelf()
        t.ok("which hears what for", [e for e in shelf.events if e != "scheme"] == [] and shelf.line()["event"] == name, shelf.events)
        systemd.asked.clear()
        t.ok("one that is there is not started again", t.cli(name)[0] == 0 and systemd.asked == [], systemd.asked)
        shelf.event(name)
        shelf.f.close()
        shelf.s.close()
        # Until the daemon has heard of the hang-up it would still tell that one.
        time.sleep(0.05)
    t.ok("a command that waits for nobody", t.cli("show")[0] == 0)
    t.until("asks once more when nobody comes, as the last one may just have been leaving", lambda: len(systemd.asked) == 2, 3)
    shelf = t.Shelf()
    t.ok("and then it is there", shelf.line()["event"] == "show")
    shelf.f.close()
    shelf.s.close()
    time.sleep(0.05)
    systemd.well = False
    t.ok("a start that fails is told", t.cli("show") == (1, "", late))
    shelf = t.Shelf()
    t.ok("and nothing opens by itself later", shelf.ask("status") and shelf.events == ["scheme"], shelf.events)
    t.stop(daemon)
    systemd.leave()
