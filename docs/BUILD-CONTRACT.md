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
  `{"event":"scheme","dark":true}` says whether the desktop wants dark: on `attach`, before any other event, and when it
  changes. Without `dark` the desktop does not say.
- `theme_add {"id":"12"}` (a copied theme) or `{"value":"TEXT"}`: puts a theme with the user's own, always in Yobu's
  format. The answer is `{"id":"sea","name":"Sea","result":"added"}`. `same`: it is there already, under this id, which may
  be that of a built-in one. `taken`: `id` and `name` are those of another own theme that has the same name (spec 7.1), and
  nothing was written; ask, and send it again with `"action":"replace"` or `"action":"both"` (it becomes "Sea 2"). For text that is no theme the `error` is `Flaw.text()`,
  a sentence for the user; it may repeat words of the text, so it is never logged.
- `theme_remove {"value":"sea"}`: deletes one of the user's own by its id. Data is null.
- `desktop {"active":true}`: from `yobu ask-portal` (below), whether the desktop wants dark. Without `active` it does not say.
  `{"action":"failed"}`: there was no answer, and the last one holds.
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
The shelf runs up to three at a time, six with those whose words are there already. YouTube, X and Reddit are asked at
their oEmbed addresses (`embed_of`), always without what a copied link of theirs says about who shared it, everything
else by its own page. A page that says no more than its site's name counts as none. X's own pages are not asked at all,
not even where a shortened link leads to one: they say nothing to programs.
The picture of an X post needs `providers.x_pictures` as well: FxTwitter is asked for it, only when X's answer has a
picture in it. That takes seconds, so the shelf starts `yobu-link early`, which prints the words on a line first. Each
line replaces the one before, and the last one is there when the program ends. The words are kept before they are
printed; a picture that comes when they are not there any more, because the clip was deleted, is dropped.
It keeps `url-previews/<BLAKE3 of the URL>.json` and `.bgra`; the daemon deletes both with the clip.

## Themes

[THEME-SPEC.md](THEME-SPEC.md) has the format, every colour and every constant; the code is `yobu.base`'s `theme*.blood`,
used by the daemon and the shelf alike. A theme file may come from anywhere: it is bounded, names no path and is never logged.

- An item whose text is a theme has `metadata.theme`: `{"dark":SMALL,"light":SMALL,"name":"Sea"}`, without the side it does
  not have; a SMALL is `{"accent":"#rrggbb","canvas":..,"card":..,"line":..,"muted":..,"onAccent":..,"text":..}`. In
  everything else it is JSON code like any other. Items without a theme have no `theme` at all, and neither have secrets.
  A theme is recognised when it is copied: one from before that gets its `theme` when it is copied again.
- The daemon writes and deletes the files in `~/.config/yobu/themes`; the shelf only reads them, and watches the folder.
- Choosing one is a change of the settings (`theme_source`, `[theme]`), saved with `settings_update` like any other. The
  settings may hold the id of a theme or its name; `Themes.called` is the one place that says which theme is meant.
- What the desktop wants comes from its settings portal on D-Bus: `color-scheme` is read when the daemon starts, and again
  when the portal starts or says that it changed. The bus starts a portal for this only if `mode` is `desktop`.
  The portal refuses a program it may not look at, as the daemon is one (`lock_down`). So the daemon only listens for
  the change, and the short-lived `yobu ask-portal`, which holds nothing, asks and sends it the answer. It waits a minute
  for a slow portal.
- `yobu theme list`, `show` and `check` read the files themselves; `use`, `add` and `remove` ask the daemon. They exit with
  0, with 1 and the reason on stderr when it was not done or the file is no theme, and with 2 when there is no such command.
- `[theme] mode` is `dark` for a config file that does not say, so that no shelf changes with an update. The file of a new
  installation says `desktop`.

```
Theme.read(text) -> Reading { theme, strays } fails { Flaw { line, why } }   // ours, T3 Code's and VS Code's
Theme.write(t) -> str                                 // our format, tidy
may_be_theme(text) -> bool                            // cheap: before reading what was copied
Theme.card(t) -> ThemeCard                            // for metadata.theme
Theme.side(t, dark) -> Option<Side>, Side.colors(s) -> Colors       // all 23 colours, about 40 us
Side.weak(s) -> Vec<Weak { name, on, has, needs }>    // pairs that are hard to read
Colors.telling(c, what: Telling) -> Colors            // what to draw a warning, a question, a covered clip, a note or a button
                                                      // that deletes in: the theme's colours, or Yobu's where those could not
                                                      // be read. The wallpaper's colours stay as they are
Colors.small(c) -> SmallShelf, SmallShelf.colors(s) -> Colors       // a tile or a card, and back for drawing
themes_dir() -> str, Themes.load(dir) -> Themes { all: Vec<Listed { id, own, theme }>, broken: Vec<Broken { file, why }> }
Themes.called(t, name) -> Option<u64>, theme_called(dir, name) -> Option<Listed>   // by id, else by name; without the list
Themes.side_of(t, config, dark) -> str                // the id of what a side wears, Yobu's own standing in
slug_of(name) -> str, same_name(a, b) -> bool         // the id of a name; two names with one id are the same
add_theme(dir, t, how) -> Added { id, name, result }, remove_theme(dir, id)
Config.wear(c, desktop: Option<bool>, scheme_text(), themes_dir()) -> Worn { colors, motion, dark }
Config.choose(mut c, id, theme, only: Option<bool>)   // both sides it has, or one: .Some(true) is dark
scheme_path(), scheme_text(), scheme_colors(scheme) -> Option<Colors>   // Caelestia's file: the wallpaper's colours
```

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
Store.insert(mut s, c: Capture, cfg: Config, now: i64) -> Inserted { id: i64, fresh: bool, rest: u64 }   // dedupe, then retention if fresh; a text is judged up to `rest`, 0 is all that is needed; c.theme comes back as metadata.theme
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

## How the shelf moves

A command acts at once and the motion follows: nothing waits for a movement, and one that is turned around goes on from where
it is. Places, sizes and strengths are the compositor's work, moved by a `Spring`, which keeps its speed, or by a `Clock`,
which goes evenly from one end to the other in the time that the theme's motion gives it (`motion.blood`, `pace_of`).

What a theme's motion draws itself is in `light.blood` and `cover.blood`, and only this is painted for every frame:

- the light on the lip of the shelf while it comes or goes (`App.lay_lip`);
- the line around the chosen card while the light runs along it (`Ring`). The one of the card before only fades;
- the one `Veil`: a card that is deleted or comes back with Undo, or the cover of a secret. If a second one needs it, one that
  goes is gone at once, and one that comes back fades in. More than one card that goes with one change only fades.

`Look.cover`, what lies over a secret at rest, is drawn once for a theme, a size and a scale. The lock, the words and the
dots on it get the nearest colour that has a contrast of 4.75 with all that is behind them. The motion `yobu` has none.
Its faint layers are drawn on a `Pen.fine_plate`, which is rounded to 8 bits once: rounded after each, they leave streaks.

- The words of a secret are never on a surface that is seen while its cover moves, also not behind another one: `turn_cover`
  takes them away before the first frame of the cover, and `step_veil` lets them come when it has gone. A shown secret that
  the tab, the search or another program takes away is covered first (`turn_cards`) and goes as that. A file marked as one
  has no cover, but what is in it is gone at once too.
- The shelf comes and goes as a whole: nothing on it is faint on the way, and nothing shines through it.
- First goes what leaves, then the others move up (`App.move_up`), then comes what is new, when no other card is where it
  stands (`App.is_clear`). Another command on the way sends them on from where they are: no card ever jumps. One that would
  have to pass over others goes out where it is and comes in where it belongs (`part_ways`). Search results are there at once.
- The surface of a veil that is turned around stays: taken off and put on again it is missing for one frame.
- Questions, warnings and what says why something is off never have an effect of a theme.
- At rest there is no clock that runs, and the drawings of the lip and of the veil are given back (`Stage.bare`).

## Settings window

Part of `yobu-shelf`. A change applies at once: the shelf wears it right away and `settings_update` follows 0.4 s
later, with `base_revision`. A change that keeps less history deletes items at the daemon, so it is asked about
first, like network permission, deleting the analysis and restoring the defaults. When another program changed the
file, the window shows its settings, and says so when a change made in the window was lost by that.

The page Themes shows what `Themes.load` finds, and reads the folder again when a file in it changes. Pasting a theme and
deleting one go through the daemon; a deleted one keeps its tile and its file for five seconds, for Undo, or until the
page is left. It stays when it was chosen, added or changed again in that time: `theme_add` answers `same` and touches
the file, and the shelf compares the file's time.

The card of a copied theme sends `theme_add` with the item's id; `taken` makes the card ask. Once the theme is with the
others the settings follow: through the window when it is open, else with `settings_get` and `settings_update`, and the
shelf wears them when the daemon has saved them.

The shelf and the window change their colours in one frame: `App.dress` marks everything, and nothing is shown before
all of it is drawn anew.
