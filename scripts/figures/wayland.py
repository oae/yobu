"""A small Wayland client for scripts/figures.sh: it watches a part of a screen, types, scrolls, and has a clipboard.
Times are milliseconds. Those of a picture come from the compositor, so this program being Python does not change them."""
import array, mmap, os, select, socket, struct, time

ARGS = {"u": "I", "i": "i", "f": "i"}
# Interfaces it uses, and which of their events carry what: (name, arguments), in the order of the protocol.
EVENTS = {
    "wl_display": [("error", "uus"), ("delete_id", "u")],
    "wl_registry": [("global", "usu"), ("global_remove", "u")],
    "wl_callback": [("done", "u")],
    "wl_output": [("geometry", "iiiiissi"), ("mode", "uiii"), ("done", ""), ("scale", "i"), ("name", "s"), ("description", "s")],
    "zwlr_screencopy_frame_v1": [("buffer", "uuuu"), ("flags", "u"), ("ready", "uuu"), ("failed", ""), ("damage", "uuuu"), ("dmabuf", "uuu"), ("buffer_done", "")],
    "ext_data_control_device_v1": [("data_offer", "n"), ("selection", "u"), ("finished", ""), ("primary_selection", "u")],
    "ext_data_control_offer_v1": [("offer", "s")],
    "ext_data_control_source_v1": [("send", "sh"), ("cancelled", "")],
}
NEEDED = {"wl_shm": 1, "wl_seat": 1, "zwlr_screencopy_manager_v1": 3, "zwp_virtual_keyboard_manager_v1": 1,
          "zwlr_virtual_pointer_manager_v1": 1, "ext_data_control_manager_v1": 1}
KEYMAP = b"""xkb_keymap { xkb_keycodes { include "evdev" }; xkb_types { include "complete" };
xkb_compat { include "complete" }; xkb_symbols { include "pc+us+inet(evdev)" }; };\0"""


def now():
    return time.clock_gettime_ns(time.CLOCK_MONOTONIC) / 1e6


class Client:
    def __init__(self):
        self.s = socket.socket(socket.AF_UNIX)
        self.s.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"]))
        self.last, self.kinds, self.heard = 1, {1: "wl_display"}, {}
        self.data, self.fds, self.have = b"", [], {}
        self.outputs, self.offers, self.selection, self.offered_at = {}, {}, 0, 0.0
        self.taken = False
        self.on(1, "error", lambda *a: (_ for _ in ()).throw(RuntimeError(f"Wayland: {a}")))
        self.registry = self.new("wl_registry")
        self.on(self.registry, "global", self.came)
        self.send(1, 1, "u", self.registry)
        self.sync()
        for name, version in NEEDED.items():
            setattr(self, name.split("_v1")[0], self.bind(name, version) if name in self.have else 0)
        self.sync()

    # The wire.
    def new(self, kind):
        self.last += 1
        self.kinds[self.last] = kind
        return self.last

    def on(self, id, event, f):
        self.heard[id, event] = f

    def send(self, id, opcode, form="", *args, fds=()):
        body = b""
        for kind, a in zip(form, args):
            if kind == "s":
                a = a.encode() + b"\0"
                body += struct.pack("I", len(a)) + a + b"\0" * (-len(a) % 4)
            else:
                body += struct.pack(ARGS[kind], int(a * 256) if kind == "f" else a)
        line = struct.pack("II", id, (8 + len(body)) << 16 | opcode) + body
        if fds:
            socket.send_fds(self.s, [line], list(fds))
        else:
            self.s.sendall(line)

    def read(self, wait_ms, also=()):
        """Hears what the compositor says, for at most so long. True for the other descriptors that have something."""
        ready = select.select([self.s, *also], [], [], max(wait_ms, 0) / 1000)[0]
        if self.s in ready:
            data, fds, _, _ = socket.recv_fds(self.s, 1 << 16, 16)
            if not data:
                raise RuntimeError("the compositor is gone")
            self.data += data
            self.fds += fds
            while len(self.data) >= 8:
                id, head = struct.unpack_from("II", self.data)
                if len(self.data) < head >> 16:
                    break
                body, self.data = self.data[8:head >> 16], self.data[head >> 16:]
                self.event(id, head & 0xFFFF, body)
        return [x for x in ready if x is not self.s]

    def event(self, id, opcode, body):
        table = EVENTS.get(self.kinds.get(id), [])
        if opcode >= len(table):
            return
        name, form = table[opcode]
        args, at = [], 0
        for kind in form:
            if kind == "h":
                args.append(self.fds.pop(0))
                continue
            v = struct.unpack_from("i" if kind == "i" else "I", body, at)[0]
            at += 4
            if kind == "s":
                args.append(body[at:at + max(v - 1, 0)].decode())
                at += v + -v % 4
            else:
                args.append(v)
        f = self.heard.get((id, name))
        if f:
            f(*args)

    def sync(self):
        done = []
        id = self.new("wl_callback")
        self.on(id, "done", done.append)
        self.send(1, 0, "u", id)
        while not done:
            self.read(5000)

    def came(self, number, name, version):
        self.have[name] = (number, version)
        if name == "wl_output" and version >= 4:
            id = self.bind(name, 4)
            self.on(id, "name", lambda text: self.outputs.__setitem__(text, id))

    def bind(self, name, version):
        id = self.new(name)
        self.send(self.registry, 0, "usuu", self.have[name][0], name, version, id)
        return id

    # The screen.
    def watch(self, output, x, y, w, h, ms, act):
        """Calls `act` and says when that part of the screen changed in the `ms` after it: milliseconds since the call."""
        state, seen, changes, start = {}, None, [], None
        first = True
        while True:
            state.clear()
            f = self.new("zwlr_screencopy_frame_v1")
            self.on(f, "buffer", lambda fmt, w_, h_, stride: state.update(shape=(fmt, w_, h_, stride)))
            self.on(f, "buffer_done", lambda: state.update(told=True))
            self.on(f, "ready", lambda hi, lo, ns: state.update(at=((hi << 32) | lo) * 1e3 + ns / 1e6))
            self.on(f, "failed", lambda: state.update(failed=True))
            self.send(self.zwlr_screencopy_manager, 1, "uiuiiii", f, 0, self.outputs[output], x, y, w, h)
            while "told" not in state and "failed" not in state:
                self.read(1000)
            if "failed" in state:
                raise RuntimeError("the compositor gives no picture of that part of the screen")
            buffer, pixels = self.buffer(state["shape"])
            self.send(f, 0 if first else 2, "u", buffer)
            if not first and start is None:
                start = now()
                act()
            while "at" not in state and "failed" not in state:
                left = 1000 if start is None else start + ms - now()
                if left <= 0:
                    self.send(f, 1)
                    return changes
                self.read(left)
            got = pixels[:]
            if not first and got != seen:
                t = state.get("at", 0)
                changes.append((t if now() - 200 < t < now() + 50 else now()) - start)
            seen, first = got, False
            self.send(f, 1)
            self.kinds.pop(f)

    def buffer(self, shape, kept={}):
        if shape not in kept:
            fmt, w, h, stride = shape
            fd = os.memfd_create("figures")
            os.ftruncate(fd, stride * h)
            pool, id = self.new("wl_shm_pool"), self.new("wl_buffer")
            self.send(self.wl_shm, 0, "ui", pool, stride * h, fds=[fd])
            self.send(pool, 0, "uiiiiu", id, 0, w, h, stride, fmt)
            kept[shape] = id, mmap.mmap(fd, stride * h)
        return kept[shape]

    # Hands.
    def hands(self):
        self.keys, self.mouse = self.new("zwp_virtual_keyboard_v1"), self.new("zwlr_virtual_pointer_v1")
        self.send(self.zwp_virtual_keyboard_manager, 0, "uu", self.wl_seat, self.keys)
        fd = os.memfd_create("keymap")
        os.write(fd, KEYMAP)
        self.send(self.keys, 0, "uu", 1, len(KEYMAP), fds=[fd])
        self.send(self.zwlr_virtual_pointer_manager, 0, "uu", self.wl_seat, self.mouse)
        self.sync()

    def key(self, code, down=None):
        for on in [1, 0] if down is None else [int(down)]:
            self.send(self.keys, 1, "uuu", int(now()) & 0xFFFFFFFF, code, on)
            if down is None and on:
                self.sync()
                time.sleep(0.02)

    def move(self, dx, dy):
        self.send(self.mouse, 0, "uff", int(now()) & 0xFFFFFFFF, dx, dy)
        self.send(self.mouse, 4)

    def wheel(self, amount):
        """A touchpad's movement by so many pixels."""
        self.send(self.mouse, 5, "u", 1)
        self.send(self.mouse, 3, "uuf", int(now()) & 0xFFFFFFFF, 0, amount)
        self.send(self.mouse, 4)

    # The clipboard.
    def clipboard(self):
        self.device = self.new("ext_data_control_device_v1")

        def offer(id):
            self.kinds[id] = "ext_data_control_offer_v1"
            self.offers[id] = []
            self.on(id, "offer", self.offers[id].append)

        def selection(id):
            self.selection, self.offered_at = id, now()

        self.on(self.device, "data_offer", offer)
        self.on(self.device, "selection", selection)
        self.send(self.ext_data_control_manager, 1, "uu", self.device, self.wl_seat)
        self.sync()

    def copy(self, mime, data):
        """Puts `data` on the clipboard. It is handed out while this program reads what the compositor says."""
        id = self.new("ext_data_control_source_v1")

        def hand_out(_, fd):
            with os.fdopen(fd, "wb") as f:
                try:
                    f.write(data)
                except BrokenPipeError:
                    pass
            self.taken = True

        self.on(id, "send", hand_out)
        self.on(id, "cancelled", lambda: self.send(id, 1))
        self.send(self.ext_data_control_manager, 0, "u", id)
        self.send(id, 0, "s", mime)
        self.send(self.device, 0, "u", id)

    def ask(self, mime):
        """The clipboard as `mime`: a descriptor to read it from."""
        r, w = os.pipe()
        self.send(self.selection, 0, "s", mime, fds=[w])
        os.close(w)
        return r
