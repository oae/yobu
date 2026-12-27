# Build contract (Blood rewrite)

The rule for every part: only what Yobu uses, nothing more. No community Blood packages. Blood's own
`std` and `pkg/*` are fine. C libraries: SQLCipher (`store`), ncnn (`lens`), and the desktop's own
cairo/pango/fontconfig/xkbcommon (`shelf`). Nothing else.

## Programs

| Binary | Package | Lives | Never does |
|---|---|---|---|
| `yobu` | `yobu.daemon` | always; also the CLI | decode images, run models, draw, touch the network |
| `yobu-shelf` | `yobu.shelf` | from open until 60 s after close | decode images, read the database |
| `yobu-lens` | `yobu.lens` | while there is a job | touch the network |
| `yobu-link` | `yobu.link` | one URL | anything but HTTPS metadata |
| `yobu-plug` | `yobu.plug` | one action of a plugin, or while the shelf is open | anything but read 0, write 1, end |

Libraries: `yobu.base` (types, config, protocol, safe files), `yobu.wire` (Wayland wire client), `yobu.store`
(SQLCipher), `yobu.looks` (a plugin for cards that stays awake; nothing uses it yet). Installed to `~/.local/bin/yobu` and
`~/.local/lib/yobu/yobu-*`; a program finds its siblings next to its own `/proc/self/exe` first, then in `../lib/yobu`.

## Control socket: `$XDG_RUNTIME_DIR/yobu/control.sock` (0600, directory 0700, peer uid checked)

One JSON object per line each way: `{"method":"x","params":{..}}` then `{"ok":true,"data":..,"error":null}`.
A connection may send several requests; replies come in order. Request lines are capped at 1 MiB.
There is room for 64 connections: when they are all taken a new one replaces the oldest that waits for nothing.
One that does not take its answer within a minute is let go.
CLI output stays what it is today (checklist items 3 to 15): the reply's `data` as one compact line.
Only `yobu query` changes it: without `--secrets` a sensitive clip has the title `Hidden content` and no preview.

Same as today, same shapes: `query`, `action`, `url_source`, `settings_get`,
`settings_update`, `vision_details`, `vision_command`, `vision_activity`, `status`.
`query` also takes `kind`: one of the item kinds, or `favorite`; `limit` may be up to 1000. Of clips copied in the
same second the newest comes first. `ingest`, `thumbnail`, `file_preview` and the hidden CLI commands for them are gone:
capture is in the daemon, previews come from `yobu-lens`.

New:

- `vision_command {"action":"copy","id":"12"}`: puts the text read in a picture on the clipboard, as a new item.
- `attach {"role":"shelf"}`: this connection now also gets event lines, any time, between replies:
  `{"event":"show","monitor":"DP-1"}`, `{"event":"toggle","monitor":"DP-1"}`, `{"event":"hide"}`,
  `{"event":"settings","monitor":"DP-1"}`, `{"event":"changed"}` (history or image results changed: re-query).
  An event line always has `event`; a reply always has `ok`.
- `show`, `toggle`, `hide`, `settings`: sent by the CLI and tray. The daemon records the focused window and
  monitor from Hyprland's socket, then sends the event to the attached shelf. With none attached it asks
  systemd over D-Bus to start `yobu-ui.service` and delivers the event on `attach`.
- `payload {"id":"12"}`: the reply line's `data` is `{"mime":..,"size":N,"created":..}`, then exactly N raw bytes.
- `job_next {}`: for `yobu-lens`. `data` is null (nothing to do: exit) or
  `{"job":"code","id":"12","size":N}` or `{"job":"vision","id":"12","revision":R,"mime":..,"size":N,"ocr":bool,"objects":bool}`,
  then N raw bytes (code jobs: at most 2048 bytes, first 1024 + last 1024).
- `job_done {"job":"code","id":"12","detector":..,"language":..|null,"confidence":0.98}` or
  `{"job":"vision","id":"12","revision":R,"ocr_text":..,"labels":[{"label":..,"confidence":..,"count":n}],"ocr_model":..,"object_model":..,"error":..|null}`.
  For text that looks like a secret the error is `sensitive`, nothing of the text is sent, and the clip gets marked.

The daemon starts `yobu-lens work` when jobs are waiting. While the shelf is open (`vision_activity`) image analysis is
paused, except for pictures copied since 5 s before it opened. It is restarted at most once per 2 s, for a new picture
at once. A job whose worker dies is failed with `inference_failed`, never retried by itself. For 0.4 s after a request to
show the shelf the lens is stopped (SIGSTOP, `calm_until`): its niceness means nothing to a program in another unit.

A copy is left out when Hyprland runs but does not say within a second which window has the focus: it may be one of an
excluded application. Without Hyprland the source is `unknown` and the copy is kept.
When that window is a screenshot tool (`shot_tool`), a second question, `j/clients`, finds the other windows: a picture gets
the application used last on the tool's workspace as its source, and the title `Screenshot`. It is left out when any window
there, or the one used last anywhere, is of an excluded application. The selection that a compositor announces right after
the daemon binds the clipboard is dropped.

A direct paste is Hyprland's `send_shortcut` with the code of a key. Hyprland presses it in the first layout of the keymap,
whichever one is in use, so the daemon reads from the keymap where V is there (`key_of_v`). A V asked for by name can be
another key: Hyprland looks it up in the layout in use and remembers the answer.

## Previews: `yobu-lens preview`, started by the shelf

One JSON line in, one out: `{"id":"12","kind":"image"|"file","w":680,"h":556}` gives
`{"id":"12","previewKind":"image","path":"/run/user/1000/yobu/previews/12-1789000000-680x556.bgra","w":..,"h":..,"width":..,"height":..,"size":..}`:
premultiplied BGRA rows with no header, `width`/`height` the original size. The answer's `w` x `h` is the size to
show the picture at, never cropped: it fills the box asked for, or is whole inside it when filling would cut off
more than a fifth; at most twice the original. The file name keeps the size asked for.
Other `previewKind`s are today's (`collection`, `directory`, `text`, `none`), or `{"id":..,"error":"code"}`.
It gets bytes from the daemon with `payload`. Cache key: clip id + created time, so a reused id never shows an old picture.
The newest 48 pictures are kept; the daemon deletes those of a deleted clip.

## Link previews: `yobu-link`, one URL each

The URL is a line on its input. It prints one line: a `UrlPreview`
(`{"title":..,"description":..,"host":..,"imagePath":..,"w":..,"h":..}`, the picture as rows like a preview) with exit 0,
or `{"error":"code"}` with exit 1. It needs `url_preview.enabled`, `providers.url_preview.enabled` and
`providers.url_preview.network`. The shelf or the CLI starts it, never the daemon, which may not use the network.
The shelf runs up to three at a time. YouTube, X and Reddit are asked at their oEmbed addresses (`embed_of`), always
without what a copied link of theirs says about who shared it, everything else by its own page. A page that says no more
than its site's name counts as none.
It keeps `url-previews/<BLAKE3 of the URL>.json` and `.bgra`; the daemon deletes both with the clip.

## Plugins: `yobu-plug`

A plugin is an **image**: machine code made from Blood, without a system call in it and without a library. The same
program lays every image, whoever made it, and it has three forms:

| Command | For | In and out |
|---|---|---|
| `yobu-plug STARTER` | a `plugin.json`; reading one is a part of the program and needs no image | as `once` |
| `yobu-plug once DIGEST STARTER` | an action, a new process each time | descriptor 0 the question, 1 the answer, 3 the image |
| `yobu-plug awake DIGEST STARTER` | looks of cards, one process while the shelf is open | 0 and 1 the bell, 3 the image, 4 and 5 shared memory: 128 KB for the question, 64 KB for the answer |

`STARTER` is the number of the process that starts it.

**The order of a start is part of the wall** (`native/host.c`, then `native/last.c`), and the first instruction of the
image is the last step:

1. Nobody may trace or dump it, it can never get more rights, and its limits are set. 0 and 1 have to be pipes: it may
   read from the one and write to the other, whatever that is.
2. The processor must have all that images are built for (x86-64-v3, Armv8.2), else it exits with 7.
3. The image is copied into memory that nobody can change any more, whatever happens to the file.
4. The BLAKE3 digest *of that copy* must be `DIGEST`, else it exits with 8.
5. The copy is laid in its place. What comes before its code can only be read, its code can never be written, its data
   never be run. All the memory that it will ever have is set aside, with nothing below the stack.
6. Every descriptor from 2 on is closed. Every signal does what it does in a new program and none is held back, whatever
   the starter had; but the five of a crash get a handler that ends the process, on a stack of its own, from its beginning
   each time. The kernel forgets the places in the C library that it writes to.
7. It asks to be killed when the thread that started it ends, and only then looks whether its process is still `STARTER`.
8. Landlock, with every right that the kernel knows; `plug.py` says when the kernel or its header knows a newer one. A
   second thread, which Landlock would leave out, ends the process before that. The processor's own clock is off, too, on
   ARM from Linux 6.12 on.
9. Everything else is given back, from the first address to the last: this program, the C library, the first stack, the
   pages where the kernel shows the time. What stays is one page with `last.c`, which therefore may call nothing outside
   of itself.
10. The wall. Behind it are three calls: read descriptor 0, write descriptor 1, end.
11. It says `W`, and only then somebody may ask. When the question is there the image is called, with four words, a stack,
    and every other register empty, the vector ones too.

A step that fails ends it with 9. A crash of the image ends it with 1, as no answer does, and the kernel's log says nothing
of it. A forbidden call is a line there, and so are, on x64, `sgdt` with its like and a touch of the old vsyscall page, both
with registers of the plugin in them. No digest is asked for anywhere else, so who starts it says what may run. A limit ends
the process, so no plugin sees one.

`YOBU_QUIET=1 scripts/build-plug.sh` builds one that also gets a core of its own while it runs, and a processor that does
not guess for it. That is off, because it costs time. The core: when others compute, every third click waits for more than
2 ms, up to 44 ms. No guessing: 0.03 ms for each click, and a third more work with a text of 1 MB.

**Once** (`Run` in `pkg/daemon/plug.blood`): with an empty environment and two pipes, which `Run` watches and closes
itself. The loop calls `Run.turn` when the token given to `Run.start` is ready and at the time that `Wait` names, until it
is `Done`. A turn never waits and does two milliseconds of work at the most: an answer goes through the door
(`door.blood`) in pieces. The daemon takes nothing apart that a plugin wrote.

- Question: two lengths as u32 LE, then the name of the action and the text. For a `plugin.json` the name is empty.
- Answer: the length of what follows as u32 LE, `T` and the text, or `F` when the plugin says that it cannot, and exit
  code 0. Of a `plugin.json` the text is its fields: id, name, by, version, about and icon, each with its length in front
  (u16 LE), the icon empty when there is none; then a byte that says what the plugin does, and that. 1, a list: its file.
  2, actions: a byte that counts them, and of each its id, its label, a byte that counts its kinds, and those. 3, looks:
  the clips they are for, and the names, counted in the same way.
- `N` instead of `T`: the `plugin.json` has a `yobu` or a `door` above 1, or `apps`, `command`, `mcp` or `secret`. Then
  nothing else of it was looked at, and the answer is "Needs a newer Yobu."
- More than one answer, a byte too many, another exit code or two seconds: nothing of it counts.
- Limits: text 1 MB, answer 4 MB, image 4 MB, 128 MB of memory, 4 MB of stack, one second of work, two seconds in all.

**Awake** (`Awake` in `pkg/looks/awake.blood`, called by nobody yet): each piece of shared memory begins with the
number of the question and a length, and a byte in the pipe says that something is there. The shelf writes the question
and reads the answer once, into memory of its own; it never maps that memory.

- Question: how many cards, and of each its kind, language and text, each with its length in front.
- **An answer holds numbers only**, all of them u32 LE: how many cards, and of each which of the names in `plugin.json` it
  gets, one colour (`0x1RRGGBB`) or 0, how many parts, and the parts: from | to << 13 | role << 26. So a plugin cannot
  change a letter or a space of what a card shows.
- One question at a time, each with its own number. A bell that nobody asked for, a second one, another number, a part
  out of order or through the middle of a letter, or a second without an answer end the process.
- Limits: 24 cards of 1,200 letters, 300 parts each, 32 MB of memory, two seconds of work for its whole life.
- It may remember what it saw, until it ends.
- **Nobody waits for it.** The bell does not block, and `Awake.end` kills and comes back; `is_collected` says when nothing
  of the process is left. The shelf holds it by a descriptor, because it collects its children in more than one place and
  their numbers come back. The shared memory is new for each process and cannot be made shorter.
- Between its answer and the next question it may work for 0.1 ms, which the shelf reads from the clock that the processor
  keeps for each process. More than that ends it: it would measure time, or keep the computer awake.

**The image**: a first page of 16,384 bytes with `YPI2` and seven u32 LE (the processor as ELF counts them, where it
begins, where its code and its data begin, how many bytes follow, how much memory it takes, how many places) and the
places, where an address stands in the data. Behind it the bytes as they lie in memory. All that a loader does is to put
them there and add the address to the places, so there is one image for Intel and AMD and one for ARM. Neither names a
system; each other system will need its own wall first.

**The kit** (`kit/`, `pkg/daemon/kit.blood`): `yobu plugin build` lets Blood translate the code, links it with
`kit/image.c`, which says "there is none" to everything that Blood's runtime asks a system for, and packs the result.
The files of the kit are inside `yobu`. `door.blood` is written anew from `plugin.json` each time. `kit/clang` stands
between Blood and clang and takes three things out of what Blood wrote; it says which.

`scripts/e2e/plug.py` tries all this with `scripts/e2e/hostile.c`, an image that knows how the program is built.

## Rules for the code

- Toolchain is pinned to 0.0.22. Every gate uses `BLOOD_QUERY_V2_COLD=1` (stale-object bug #2519) and
  `BLOOD_TOOLCHAIN_AUTO=0`: `blood check`, `blood lint`, `blood test`, `blood build`, all four. The tests of the
  daemon and of `yobu.looks` start the real `build/yobu-plug` with the plugins in `build/test-plugins`: `scripts/build.sh` and
  `scripts/build-test-plugins.sh` come first.
- `main` has no `fails`: handle every failure. An uncaught failure prints its contents to the journal.
  Never put clipboard text, search text, paths, titles or keys in a failure value or a log line.
- A trap ends the process. Bound every size and index that comes from outside; use `.get`, `std.num.clamp`,
  `wrapping_*`. `std.SecureMap` for keys from outside.
- C keeps no Blood pointer past the call. If it must, `defer keep(v)` with `priv fn keep<T>(_v: T) {}`.
- Compiler bugs to write around: `v[i] + f()?` skips the bounds check (#3996); `f(v, g(mut v))` sees the change (#917);
  `x += f(mut x)` loses a write (#1215); `let p = v[i]` then writing changes a copy (#649); a block after
  `if x is .A {}` can be skipped (#4410); `f(mut if c {a} else {b})` changes a copy (#1982); `Vec.append_copy` (#4177):
  don't use it on views of the same vector.
- Tests use made-up data, `std.r#test.TempDir` and private sockets. Never the live clipboard, database, keyring,
  `$XDG_RUNTIME_DIR/yobu`, or the live Wayland session.

## `yobu.store`: what the daemon calls

One owner, one thread. Every failure is a `yobu.base.Fault` with a fixed sentence. Times are epoch seconds, passed in.

```
pub linear struct Store
Store.open(path: str, key: [u8]) -> Store          // 32 raw bytes; refuses without an active cipher
Store.memory(why: str) -> Store                     // no key: in-memory, `why` becomes the warning
Store.close(move s)
Store.memory_only(s) -> bool, Store.warning(s) -> Option<str>
Store.insert(mut s, c: Capture, cfg: Config, now: i64) -> Inserted { id: i64, fresh: bool }   // dedupe, then retention if fresh
Store.query(s, query: str, kind: str, limit: u64, now: i64) -> Vec<Item>   // complete items: actions, icons, prettified code preview
Store.payload(s, id: i64) -> Option<Stored { mime: str, kind: str, bytes: Vec<u8>, created: i64, sensitive: bool }>
Store.touch(s, id, now)                             // copied again from history: created_at and updated_at = now
Store.set_favorite(s, id, on, now), Store.rename(s, id, title, now), Store.delete(s, id), Store.clear(s)
Store.prune(s, cfg, now)
Store.classify(s, id, digest_of: i64 /*created*/, detector, language, confidence, title) -> bool
Store.vision_enqueue(s, id, origin: str, now) -> bool, Store.vision_next(s, since: i64) -> Option<Job>
Store.vision_finish(s, r: JobResult, now) -> bool   // false when the clip was copied again meanwhile
Store.vision_drop_sensitive(s, id), Store.vision_reset(s) // running -> queued, at start
Store.vision_details(s, id) -> VisionDetails, Store.vision_status(s) -> VisionStatus
Store.vision_reindex(s, files: bool, now) -> u64, Store.vision_cancel(s, all: bool) -> u64, Store.vision_clear(s, id: Option<i64>) -> u64
Store.unjudged(s, detector: i64) -> Option<Vec<i64>>  // clips `looks_sensitive` has to see again; none once Store.judged(s, detector)
Store.words(s, id, most: i32) -> Vec<u8>, Store.plain(s, id) -> bool   // its text; whether it is there and no secret
Store.counts(s) -> Counts { items: u64, bytes: u64 }
Store.sound(s) -> bool, Store.trial(s, now), Store.again(mut s), Store.mend(mut s, now)
```

After one page that it cannot read, SQLCipher refuses everything on that connection until the file is opened again
(`again`), and that page itself comes as zeros. `sound` tells, and what hands out clips asks it. `mend` opens the file
again and finds the clips whose card is on such a page (`bad`): no list has them from then on, retention passes them by,
and they stay in the file. The daemon does this after every round of events that hurt the store. When `mend` fails, or a
change fails once more after it, history goes on in memory (`App.mend`) and the file is left alone until the next start.

## Opening links

The daemon runs in a sandbox, so it never starts a browser. `action open` copies the item and answers
`{"activated":12,"action":"open","url":"https://.."}`; the client (shelf or CLI) runs `xdg-open` with that URL as one argument.
As a systemd unit (`SYSTEMD_EXEC_PID` is its own id) the shelf puts `systemd-run --user --scope` before it (`open_link`).

## Settings window

Part of `yobu-shelf`. A change applies at once: the shelf wears it right away and `settings_update` follows 0.4 s
later, with `base_revision`. A change that keeps less history deletes items at the daemon, so it is asked about
first, like network permission, deleting the analysis and restoring the defaults. When another program changed the
file, its settings are loaded and the window says so.
