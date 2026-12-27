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

Libraries: `yobu.base` (types, config, protocol, safe files), `yobu.wire` (Wayland wire client),
`yobu.store` (SQLCipher). Installed to `~/.local/bin/yobu` and `~/.local/lib/yobu/yobu-*`; a program
finds its siblings next to its own `/proc/self/exe` first, then in `../lib/yobu`.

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

An offer with the type `x-kde-passwordManagerHint` is not read (`wanted`), not even what that type says, so any value counts.
Yobu offers a covered clip with it too, beside its own `application/x-yobu-clip`, which is looked for first (`is_ours`).

A copy is left out when Hyprland runs but does not say within a second which window has the focus: it may be one of an
excluded application. Without Hyprland the source is `unknown` and the copy is kept.
When that window is a screenshot tool (`shot_tool`), a second question, `j/clients`, finds the other windows: a picture gets
the application used last on the tool's workspace as its source, and the title `Screenshot`. It is left out when any window
there, or the one used last anywhere, is of an excluded application. The selection that a compositor announces right after
the daemon binds the clipboard is dropped.

A direct paste is Hyprland's `send_shortcut` with the code of a key. Hyprland presses it in the first layout of the keymap,
whichever one is in use, so the daemon reads from the keymap where V is there (`key_of_v`). A V asked for by name can be
another key: Hyprland looks it up in the layout in use and remembers the answer.
The window has 35 ms to get its focus. Right before the keys the daemon looks once more whose the clipboard is: if another
program took or emptied it, nothing is pressed and the request fails, which the shelf says. A program that only keeps the
clipboard alive offers the same clip again, and that still counts as the chosen one (`held`): by its mark, or by its content
where that has been read by then. It is not read while capture is paused, an excluded application is in front or it has only
a password manager's mark, and a large picture may take longer than the 35 ms. Then it could be anything, and nothing is
pressed. What still comes in from an offer that another one has replaced (`Pull.late`) says nothing about the clipboard.
A shelf that comes back to say that something failed (`unasked`) leaves the keys to the window they are in: the person types on
there, and an Enter meant for it must not paste what is first in the row now. It goes with its words, unless it is clicked or
asked for before that.

What a key or a click on the shelf means is in `sight.blood`: Ctrl+1 to 9, Enter and the mouse button mean the card that
stood at that place in the last frame the compositor had drawn when they went down, not the one there in the newest list.
Nobody has seen a place that is out of sight, so there the newest list counts. A card is no card where its buttons are, whether
they show yet or not, nor for the second click of two on what has come to that place after the first, whether that was on a
card or on a button of the empty shelf. A button of the mouse that is let go after the shelf has closed was no click: the
compositor does that by itself.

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

## Rules for the code

- Toolchain is pinned to 0.0.22. Every gate uses `BLOOD_QUERY_V2_COLD=1` (stale-object bug #2519) and
  `BLOOD_TOOLCHAIN_AUTO=0`: `blood check`, `blood lint`, `blood test`, `blood build`, all four.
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
Store.insert(mut s, c: Capture, cfg: Config, now: i64) -> Inserted { id: i64, fresh: bool, rest: u64 }   // dedupe, then retention if fresh; a text is judged up to `rest`, 0 is all that is needed
Store.query(s, query: str, kind: str, limit: u64, now: i64) -> Vec<Item>   // complete items: actions, icons, prettified code preview
Store.payload(s, id: i64) -> Option<Stored { mime: str, kind: str, bytes: Vec<u8>, created: i64, sensitive: bool }>
Store.touch(s, id, now)                             // copied again from history: created_at and updated_at = now
Store.set_favorite(s, id, on, now), Store.rename(s, id, title, now)
Store.delete(s, id), Store.clear(mut s, sure: bool) // also reaches a file that history had to leave; fails with ASKS before it loses favorites
Store.prune(s, cfg, now)
Store.classify(s, id, digest_of: i64 /*created*/, detector, language, confidence, title) -> bool
Store.vision_enqueue(s, id, origin: str, now) -> bool, Store.vision_next(s, since: i64) -> Option<Job>   // `id` and `revision` only
Store.vision_finish(s, r: JobResult, now) -> bool   // false when the clip was copied again meanwhile
Store.vision_reset(s)                               // running -> queued, at start
Store.vision_details(s, id) -> VisionDetails, Store.vision_status(s) -> VisionStatus
Store.vision_reindex(s, files: bool, now) -> u64, Store.vision_cancel(s, all: bool) -> u64, Store.vision_clear(s, id: Option<i64>) -> u64
Store.waiting(s) -> Vec<i64>                        // clips whose text is not judged to its end: covered until `harmless` or `cover`
Store.unjudged(s, detector: i64) -> Option<Vec<i64>>  // clips an older detector has seen; none once Store.judged(s, detector)
Store.words(mut s, id, at: u64, most: u64) -> Vec<u8>, Store.plain(s, id) -> bool   // a piece of its text; whether it is there and no secret
Store.harmless(mut s, id) -> i64, Store.cover(mut s, id)   // what the rest of its text is; when it was copied, if its language is worth a look
Store.counts(s) -> Counts { items: u64, bytes: u64 }
Store.sound(s) -> bool, Store.trial(s, now), Store.again(mut s), Store.afresh(mut s), Store.leave(mut s)
Store.mend(mut s, sure: bool) -> Loss               // `sure`: also when the disk fails to read, which is DISK otherwise
Store.aside(s) -> Option<i64>, Store.age(s, now), Store.drop_aside(s)    // `yobu.db-damaged`: since when, its end, away with it
damaged(why: str) -> bool                           // whether a Fault with this sentence is the fault of the file
```

After one page that it cannot read, SQLCipher refuses everything on that connection until the file is opened again
(`again`), and that page itself comes as zeros. `sound` tells, and what hands out clips asks it.

SQLite cannot delete or change a row whose content is on a damaged page, often not one next to it either, and an index
or a small table with such a page can stop every new clip. So a damaged file does not stay in use: `mend` writes what
can be read into `yobu.db-new` and renames that over `yobu.db`. A page counts as damaged only when it could not be read
after all `PAUSES`, each time from the disk (`read_anew`). `Loss` says what the new file lacks: with any loss, the old one
first gets a second name, `yobu.db-damaged`. A clip without its card is gone, one without its content has `payload` NULL
and no `placeholder`. When too much would be lost, or marks that keep clips, or when the disk cannot read the file to its
end (`legible`), it fails and changes nothing. A fault of the disk and a damaged page come with the same code, so only that
second look tells them apart. **Every new table has to be copied in `Store.fill`**; the search indexes fill themselves by
their triggers. What deletes for good has to call `drop_aside` too.

In the daemon, whatever uses the store because of a request, a copy or a timer goes through `App.answer`, `App.tried` or
`App.surely`: on a fault that is `damaged` they call `App.mend` and try again. The first time within ten seconds that only
opens the file again (`afresh`), the second time it calls `Store.mend`. Only `damaged` may lead there: a full disk, a lock or
too little memory costs the one change. When `mend` fails, the old file stays in use as long as `trial` can list it, and the
next attempt is ten minutes later; otherwise, or when `App.surely` still cannot save a copy, history goes on in memory
(`App.leave`). `App.go_back` then tries the file after 5 s, after 10 s and so on up to an hour, and `clear` opens it too.

A clip is hidden if `clips.sensitive` is set **or** its id is in `clip_covered`: every new SQL that tells secrets apart has to
ask for both. The second is for what is known only after a clip came, because changing its own row walks and writes the whole
content, 15 ms for 4 MB. `App.rescan` judges long texts in pieces (`piece_sensitive`, `next_piece`), new ones back to back,
the history with a tenth of the time. When a page of `clip_covered` is damaged nobody knows what it covered: every text waits
again then, and a picture without a result stays covered.

## Opening links

The daemon runs in a sandbox, so it never starts a browser. `action open` copies the item and answers
`{"activated":12,"action":"open","url":"https://.."}`; the client (shelf or CLI) runs `xdg-open` with that URL as one argument.
As a systemd unit (`SYSTEMD_EXEC_PID` is its own id) the shelf puts `systemd-run --user --scope` before it (`open_link`).

## Settings window

Part of `yobu-shelf`. A change applies at once: the shelf wears it right away and `settings_update` follows 0.4 s
later, with `base_revision`. A change that keeps less history deletes items at the daemon, so it is asked about
first, like network permission, deleting the analysis and restoring the defaults. When another program changed the
file, its settings are loaded and the window says so.
