# Build contract

How Yobu, a launcher with a clipboard history, is built: its programs, the protocol between them and the rules for the code.

The rule for every part: only what Yobu uses, nothing more. No community Blood packages. Blood's own
`std` and `pkg/*` are fine. C libraries: SQLCipher (`store`), ncnn (`lens`), and the desktop's own
cairo/pango/harfbuzz/fontconfig/xkbcommon (`shelf`; pango brings harfbuzz along). Nothing else.

## Programs

| Binary | Package | Lives | Never does |
|---|---|---|---|
| `yobu` | `yobu.daemon` | always; also the CLI | decode images, run models, draw, touch the network |
| `yobu-shelf` | `yobu.shelf` | from open until 60 s after close | decode images, read the database |
| `yobu-lens` | `yobu.lens` | while there is a job | touch the network |
| `yobu-link` | `yobu.link` | one URL, one question to GitHub, or while the shelf shows threads | anything but HTTPS metadata, Yobu's own releases, and T3 Code on this computer |
| `yobu-plug` | `yobu.plug` | one question to a plugin, or while the shelf is open | anything but read 0, write 1, end |

Libraries: `yobu.base` (types, config, protocol, safe files), `yobu.wire` (Wayland wire client), `yobu.store`
(SQLCipher), `yobu.looks` (a plugin for cards that stays awake; nothing uses it yet). Installed to `~/.local/bin/yobu` and
`~/.local/lib/yobu/yobu-*`; a program finds its siblings next to its own `/proc/self/exe` first, then in `../lib/yobu`.

Plugins that come with Yobu are in `assets/plugins/<name>/` when they are lists, and in `plugins/<name>/` when they have code.
`scripts/build-plugins.sh` puts both into `build/plugins`, those with code built by `yobu plugin build` and with the image for this
processor alone: half the size, and half to read. From there they get installed to `plugins/<name>/` beside the siblings, so
`yobu.base.sibling("plugins/emoji/items.tsv")` finds them in both places. The script then writes the digest of each into
`pkg/base/shipped.blood` (`SHIPPED`), which git ignores and `yobu` holds. The commit, its day and time and the track stand there too (`BUILD`, `BUILD_DAY`, `BUILD_TIME`, `TRACK`), for
`yobu --version`, the page About and updates: with a `+` when something has changed since, and empty without a checkout. Only `yobu` can build a plugin and tell a digest, so the
script builds another one first, `build/stage/yobu`, with the list as it was, and again only when something in it changed. Nothing
compiles without that file: the script comes before `blood check`, and `scripts/build.sh` calls it. An image is the same file each
time it is built with the same clang and lld, so building anew asks nobody again. What the tests start is in `build/test-plugins`,
hostile images too, and is never installed.

## Control socket: `$XDG_RUNTIME_DIR/yobu/control.sock` (0600, directory 0700, peer uid checked)

One JSON object per line each way: `{"method":"x","params":{..}}` then `{"ok":true,"data":..,"error":null}`.
A connection may send several requests; replies come in order. Request lines are capped at 1 MiB.
Raw bytes that belong to an answer come right behind its line, before any event (`answer_raw`, `Pipe.bytes`), and the line
says how many they are: `payload`, `source_data`, `plugin_look`, `run_result`, `job_next`. A refusal has none.
There is room for 64 connections: when they are all taken a new one replaces the oldest that waits for nothing.
One that does not take its answer within a minute is let go.
CLI output stays what it is today (checklist items 3 to 15): the reply's `data` as one compact line.
Only `yobu query` changes it: without `--secrets` a sensitive clip has the title `Hidden content` and no preview.

Same as today, same shapes: `query`, `action`, `url_source`, `settings_get`,
`settings_update`, `vision_details`, `vision_command`, `vision_activity`, `status`.
`query` also takes `kind`: one of the item kinds, or `favorite`; `limit` may be up to 1000. Of clips copied in the
same second the newest comes first. The shelf's own connection also gets `has`, the kinds there are clips of (`favorite`
first), and nobody else does. With `"count":true` the answer has `total`, how many clips there are for these words and this kind; 1000 is
"1000 or more". An item has `metadata.made`, the name of the plugin that made it ("" when a damaged page took
the name), and `metadata.quiet` when its link is a plugin's: it is not looked up then, and has no `open` in its `actions` unless it is the person's own link
with less in it (`yobu.base.is_shorter`, table `clip_shorter`).
While there is a history file that cannot be opened nobody knows which links are, so all of them are quiet.
`ingest`, `thumbnail`, `file_preview` and the hidden CLI commands for them are gone: capture is in the daemon, previews come
from `yobu-lens`.

New:

- `action {"id":"12","action":"place","value":"7"}`: the favorite 12 stands right behind the favorite 7 from now on, before all others with
  "". Refused when one of them is no favorite.
- `vision_command {"action":"copy","id":"12"}`: puts the text read in a picture on the clipboard, as a new item. Refused
  while image search is off.
- `smooth {"action":"begin","limit":35}`, `end`, `read`, `copy`: what `yobu smooth` does. From `begin` on the shelf counts its pictures
  (`pkg/shelf/smooth.blood`), at `{"event":"smooth"}` or at an opening that says when it was asked for (`at`); `{"event":"leave"}` has a
  closed one end first, so that the first opening starts its program. At `{"event":"smooth_end"}` it says its report with the action
  `said`, which only its own channel may. When nobody counts that costs the shelf one look at a `bool` a round.
- **The shelf's own channel** (`Peer.own`, `pkg/daemon/own.blood`) has the same lines and is no connection to this socket:
  the daemon makes a pair of sockets without a name and hands one end to the shelf as its standard input when systemd starts
  it (`App.start_shelf`: `StartTransientUnit`, the unit is called `yobu-shelf-PID-N.service`). There is one or none, and
  nothing that a client says makes it the shelf. The shelf takes its end first of all (`Pipe.own`), so that no program it
  starts gets it. When it hangs up everything that was open there ends (`close_own`); when the daemon does, the shelf closes
  and leaves, and only what it still had to delete goes to the next daemon over this socket (`delete_late`).
- On it there are also event lines, any time, between replies: `{"event":"show","monitor":"DP-1"}`,
  `{"event":"toggle","monitor":"DP-1","x":700,"y":300}`, `{"event":"hide"}`, `{"event":"settings","monitor":"DP-1"}`, `{"event":"changed"}`
  (history or image results changed: re-query). An event line always has `event`; a reply always has `ok`.
  `{"event":"scheme","dark":true}` says whether the desktop wants dark: as the first line of all, and when it changes. Without
  `dark` the desktop does not say.
- `theme_add {"id":"12"}` (a copied theme) or `{"value":"TEXT"}`: puts a theme with the user's own, always in Yobu's
  format. The answer is `{"id":"sea","name":"Sea","result":"added"}`. `same`: it is there already, under this id, which may
  be that of a built-in one. `taken`: `id` and `name` are those of another own theme that has the same name (spec 7.1), and
  nothing was written; ask, and send it again with `"action":"replace"` or `"action":"both"` (it becomes "Sea 2"). For text that is no theme the `error` is `Flaw.text()`,
  a sentence for the user; it may repeat words of the text, so it is never logged.
- `theme_remove {"value":"sea"}`: deletes one of the user's own by its id. Data is null.
- `desktop {"active":true}`: from `yobu ask-portal` (below), whether the desktop wants dark. Without `active` it does not say.
  `{"action":"failed"}`: there was no answer, and the last one holds.
- `show`, `toggle`, `hide`, `settings`: sent by the CLI and tray. The daemon records the focused window and
  monitor from Hyprland's socket, then writes the event into the channel. With no shelf there it has systemd start one, and
  the answer comes when systemd took the job. The event is kept (`Own.told`) until the shelf's next line: if the hang-up comes
  first, the shelf was on its way out, and another one is started with the same event, once. A `toggle` during that time is a
  `show`, because nobody has seen anything yet that could be closed.
  `show {"value":"emoji"}` names a source; the event then has its whole name as `source`. `everything` is "Search all". It is never
  refused: where there is one source alone the shelf has no such place, and opens at that one.
- `plugins {}`: which plugins there are (`yobu.base.Plugins`). Everybody may ask for that.
- What only the shelf's own connection may ask for (`OWN_ONLY` in `pkg/daemon/own.blood`, types in `pkg/base/plugin.blood`):
  `sources`, `source_data`, `entry`, `plugin_look`, `plugin_allow`, `plugin_switch`, `plugin_remove`, `plugin_told`,
  `plugin_option`, `plugin_forget`, `plugin_failed`, `host_forget`, `run`, `run_result`, `run_end`, `start`, those for threads, and `about`. On any other the error is
  "Only Yobu's own window may do this.", before anything of the request is looked at: `dispatch` hands every method it does
  not know to `App.own_request`, whose first line refuses, so one that is added there cannot be forgotten. What they do stands under
  Plugins below.
- With `[clipboard] enabled = false` the error of `query`, `payload`, `url_source`, `vision_details`, `run`, `run_result`, of
  `action` but for `delete` and `clear`, of `vision_command` but for a `clear` of everything, of `run_end` but for `drop`, and
  of `theme_add` with the id of a clip is "The clipboard is switched off." (`App.withheld`, asked before everything else), and `job_next` answers null. `status`
  says `"clipboard":false`.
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

A clip that is taken out moves to the top (`App.used`), and SQLite goes through all of its bytes for that. Whoever reads a clip
of more than 1 MiB from the clipboard gets it first: its row is written (`App.rise`) once they have it, 0.1 s later if nobody
reads it, and in any case before the next request, the next copy and the end of the daemon.

A direct paste is Hyprland's `send_shortcut` with the code of a key. Hyprland presses it in the first layout of the keymap,
whichever one is in use, so the daemon reads from the keymap where V is there (`key_of_v`). A V asked for by name can be
another key: Hyprland looks it up in the layout in use and remembers the answer.
The window has 35 ms to get its focus, and has to keep it: a program cannot read the clipboard any more once another window has
it. With the keyboard Hyprland puts the pointer into the middle of the window. When the shelf lets go of its grab, a moment
before that or after it, the keyboard goes to the window under the pointer. If one floats over that middle, as Yobu's settings
often do, the daemon gives the window the keyboard once more and puts the pointer where nothing lies over it, both in one request
(`clear_pointer`): then the order does not matter. A window that is covered wholly has no such place, and may lose the keys. With
`cursor:no_warps` the pointer stays where it was, and a window that it is not over may lose them, too.
Right before the keys the daemon looks once more whose the clipboard is: if another program took or emptied it, nothing is
pressed and the request fails, which the shelf says. A program that only keeps the clipboard alive offers the same clip again,
and that still counts as the chosen one (`held`): by its mark, or by its content where that has been read by then. A text that
is no clip, an entry of a list, is -1 there (`App.give`): the same text from another program within five seconds is that one,
and no clip either. It is not read while capture is paused, the clipboard is switched off, an excluded application is in front
or it has only a password manager's mark, and a large picture may take longer than the 35 ms. Then it could be anything, and
nothing is pressed. What still comes in from an offer that another one has replaced (`Pull.late`) says nothing about the
clipboard.
A shelf that comes back to say that something failed (`unasked`) leaves the keys to the window they are in: the person types on
there, and an Enter meant for it must not paste what is first in the row now. It goes with its words, unless it is clicked or
asked for before that.

What a key or a click on the shelf means is in `sight.blood`: Ctrl+1 to 9, Enter and the mouse button mean the card that
stood at that place in the last frame the compositor had drawn when they went down, not the one there in the newest
list. Where no card was drawn yet a click means nothing. A card chosen with the arrows counts for Enter at once, before
the line around it is to see, unless that frame still shows another row, or another card at its place and not this one:
then Enter means nothing until the card is there (`Sight.lets`). One that Ctrl+Z brings back counts at once too. Where
the chosen card is out of sight, Enter takes the newest list, because nobody has seen that place, and so does a number
with Ctrl for a place where no card was drawn (`numbered`). An entry of somebody else's list has to have stood there
whole for a number (`card_whole`), with the panel in its place: where it did not, the key chooses it and brings it into
view (`use_number`), and the next one pastes it. No number starts an application. Delete, Ctrl+S and Ctrl+H take the
same card as Enter; Delete again at once takes the one that the mark went to (`App.next_one`). A shelf that is called
while it closes begins at the first card, and until that is to see no key means one. A card is no card where its buttons
are, whether they show yet or not, nor for the second click of two on what has come to that place after the first,
whether that was on a card or on a button of the empty shelf. A button of the mouse that is let go after the shelf has
closed was no click: the compositor does that by itself.

## Pictures on the clipboard of Windows and the Mac

The daemon decodes no picture there either. What another program copied as a DIB is read by `pkg/daemon/native/dib.h`, which believes
none of its numbers and is tried with odd ones by `scripts/e2e/dib.cpp`; Windows only writes the PNG. For a program that knows nothing
but a DIB, `yobu-lens pixels` takes a kept picture apart: its length in four bytes and the picture go in, width, height and the pixels
come out, blue first, from the highest row down, or nothing when it is none. On a Mac, where a picture can be of a kind that only the
Mac knows, `yobu-lens png` makes a PNG of it before it is kept.

## Previews: `yobu-lens preview`, started by the shelf

One JSON line in, one out: `{"id":"12","kind":"image"|"file","w":680,"h":556}` gives
`{"id":"12","previewKind":"image","path":"/run/user/1000/yobu/previews/12-1789000000-680x556.bgra","w":..,"h":..,"width":..,"height":..,"size":..}`:
premultiplied BGRA rows with no header, `width`/`height` the original size. The answer's `w` x `h` is the size to
show the picture at, never cropped: it fills the box asked for, or is whole inside it when filling would cut off
more than a fifth; at most twice the original. The file name keeps the size asked for.
Other `previewKind`s are today's (`collection`, `directory`, `text`, `none`), or `{"id":..,"error":"code"}`.
It gets bytes from the daemon with `payload`. Cache key: clip id + created time, so a reused id never shows an old picture.
The newest 48 pictures are kept; the daemon deletes those of a deleted clip.
For the picture of an application the line is `{"id":"e:7:1:2","kind":"icon","w":154,"h":154,"name":"sample-paint"}`: `name` is the word in
`AppCard.icon`, and `id` that of the card. It only comes back with the answer and is never a part of a file's name. The answer's
`previewKind` is `icon`, or `mask` for one that is only a shape and gets the colour of the words (`-symbolic`).

- **Where it lies** (`pkg/lens/icon.blood`): in the theme that qt6ct, GTK or KDE is set to, in what that comes from, in `hicolor`, then in
  `pixmaps`; in each the folder whose size is nearest. These folders are looked for once in the life of the lens, some 5 ms. A whole
  path is read as it is.
- **What is drawn**: a regular file of at most 512 KB that is a PNG or an SVG by its first bytes. Blood's `svg` leaves out some
  things without a word, so an SVG with one of them (`BEYOND`, a `mask`, a style sheet that is not KDE's) is not drawn, and neither is one that
  comes out empty: then it is a PNG of the same name, or none, and the card has the first letter of the name.
- The file is `icon-HASH-SIZE.bgra`, by the BLAKE3 of the word. The newest 32 are kept, counted for themselves: applications throw no
  picture of a clip out.

## Link previews: `yobu-link`, one URL each

The URL is a line on its input. It prints one line: a `UrlPreview`
(`{"title":..,"description":..,"host":..,"imagePath":..,"w":..,"h":..}`, the picture as rows like a preview) with exit 0,
or `{"error":"code"}` with exit 1. It works only when `Config.link_previews` says so. The
shelf or the CLI starts it, never the daemon, which may not use the network.
The shelf runs up to three at a time, six with those whose words are there already. YouTube, X and Reddit are asked at
their oEmbed addresses (`embed_of`), always without what a copied link of theirs says about who shared it, everything
else by its own page. A page that says no more than its site's name counts as none. X's own pages are not asked at all,
not even where a shortened link leads to one: they say nothing to programs.
The picture of an X post needs `Config.x_pictures` as well: FxTwitter is asked for it, only when X's answer has a
picture in it. That takes seconds, so the shelf starts `yobu-link early`, which prints the words on a line first. Each
line replaces the one before, and the last one is there when the program ends. The words are kept before they are
printed; a picture that comes when they are not there any more, because the clip was deleted, is dropped.
The program reads the settings when it starts. So when either permission is taken back, the shelf ends those that run
(`App.look_ups`).
It keeps `url-previews/<BLAKE3 of the URL>.json` and `.bgra`; the daemon deletes both with the clip.

## Threads of T3 Code: `yobu-link threads`, `signin`, `signout`, `answer`

The daemon has systemd start it (`link_unit`), because its own service allows Unix sockets only. The input of the program is one end of a socket
pair: a `LinkAsk` a line goes in, a `LinkSays` a line comes out, and it ends when the daemon hangs up. The unit has **no `ProtectSystem`**
and no other property that needs a mount namespace of its own: with one, `/proc/PID/fd` of others cannot be read, and so nobody could tell
who listens.

- **`local.blood` is the only plain HTTP** in Yobu. `local` takes the address apart, letter for letter; there is no resolver, proxy or
  redirect. `Wire.who` is who had the port at the sign-in (`file:PATH`, for an interpreter with the file that it runs, and before it
  `unit:NAME` for a service), looked up for each connection before a byte is sent; `same_program` compares.
- **`t3.blood` has every call that is made.** A plugin names none. All of them read but one, which sends an answer.
- `signin` is OAuth 2.1 with PKCE and a port of its own for the answer. Only the scope `orchestration:read` is taken; what can do more is
  revoked at once (`powerful`). With `answers` it has to have `orchestration:operate` as well, and one without is revoked (`weak`).
- **`answer` sends one answer, once.** It reads the question again, compares `Asked.digest` with that of the card, says `going`, and sends.
  The request is never repeated, also not when the connection was closed: after `going` every end but a clear one is `unknown`, and to a
  question with that result the daemon takes no other answer until it ends. `outcome` says what is clear: "sent" is a result with status 200,
  and 400 to 499 is a refusal. After `invalid_request` the question is read once more: only when it is gone it was answered elsewhere. systemd ends
  the program after 20 s (`ANSWER_LIMIT`), whatever holds it up; for this one call `yobu-link` itself waits as long (`Wire.wait`).
- **The daemon never waits for the socket pair.** It is non-blocking before the first line is written, and that has at most `ASK_LINE` bytes.
  `all_shown` refuses a question with longer names or values than `PART_NAMES`, which stand on no card.
- `threads` looks every 2 s and says something only when it is another. The words of a search come over the same channel. After `off` it goes on
  trying; after any other fault it ends, and the daemon starts it again only when the person asks (`threads_again`).
- **The first list may be `partial`**: only those that somebody works on. The daemon keeps the others that it had, and shows none before it
  has had all once or hears with `more` that they could not be fetched.
- A question that cannot be read at one look stays as it was at the last one (`asked_in`): somebody may be writing at it. Only when T3 Code says that
  it is gone it goes. One that makes no sense here, or is too large (`ASKED`), leaves the thread waiting without
  its words; the other threads are as they are.
- **No sign-in is left that nobody has.** `signin` gives a new one back unless the daemon says that it is kept. One that is given up goes to the
  option `signout` before `signout` starts, and leaves it when that says `over`; what is still there is tried again once at each opening. Where nobody could
  try again (`last`, and what `signin` gives back itself) `yobu-link` goes on for five minutes.

The sign-in for answers lies in the option `answering` (`answer.blood`); without one that reads there is none: signing out of reading ends both, and so
does the end of the one that reads. One that T3 Code refuses, or for another address than the one in `config.toml`, is given back as well. A sign-in that comes from the browser
counts only if what it was begun with is still so: the install, the address, and for answers the one that reads.
A question is known by its thread and its id together: two threads can call theirs the same.
On the shelf the question is open on its card (`App.quiz`). While it is, the keyboard and the pointer are for it alone and the row stands
still. Enter counts only for what stood in a frame that was shown (`Quiz.stood`), and not in the 0.4 s after a step unless something was given
since (`quiz_meant`), nor while an input method still has letters. What was given is kept until the shelf closes, unless it was sent.
An answer on its way (`Flight`) has it for longer: what was not sent, or may not have arrived, is said also when the card or the shelf is closed
(`untold`; the shelf comes back for it). What was not sent is on the card again whenever the shelf opens in the next ten minutes
(`KEEPS`), as long as the card has the same question.

In the daemon `threads.blood` keeps what came, in memory alone, and has the plugin put it in order (`threads_question`: title, project and
`STATE;MINUTES` of each). It answers with their numbers alone: a project may be called anything, so it is never a heading. One plugin for
threads can be on (`only_one`). On the shelf's channel:

| Request | |
|---|---|
| `source_data` | `threads`: a `ThreadsPage` with the state, until when the sign-in counts, and the cards; the list is id, title and project. `active`: the shelf is open; only then T3 Code is asked |
| `threads_sign` | `active` true begins a sign-in, false gives it up, without it Yobu signs out; with `action` "answers" the one for answers |
| `thread_answer` | `name` is the thread, `digest` that of the question on the card, `value` a `Given` for each part; `active`: also if it looks like a password. Says an `AnswerSaid`; with `before` it is about an answer given earlier, and this one goes nowhere |
| `answer_said` | `name` is the thread, `value` the id of its question: what became of the answer; also when the plugin is off meanwhile, which stops one that is not sent yet |
| `threads_again` | after `off`, `other` or `broken` |
| `threads_until` | a `SignedIn` for the settings: since when, until when, the state, and whether T3 Code still counts one that was given up |
| `threads_find`, `threads_found` | words for the messages, and which threads have them |
| `thread_open` | `name` is the id, `value` the activation token: the link that T3 Code gave for it, as `t3code://`, is opened by systemd |

The events `threads`, `threads_found` and `answered` say that there is something new and nothing else. `scripts/e2e/threads.py` tries all this with a made-up T3 Code.

## Updates: `yobu-link update`, `yobu install-update`, `Yobu-Setup.exe quiet`

**A release** has `yobu-update.json` beside its files, and `yobu-update.json.sig`, r and s in hex over those very bytes. `yobu.base.Release` is what
stands in it, and `scripts/update-list.py` writes it. `is_newer`: another build, no lower version, and a later commit. A build without a checkout knows
no time of its own and only goes by the number. The points that belong to the two keys are in `pkg/base/updates.blood`, and nothing overrides them.

**Who does what** (`pkg/daemon/update.blood`). The daemon has systemd start `yobu-link update` with one end of a channel, as for threads, and sends it
one `UpdateAsk`: without a tag it asks for the newest list of a track, with one it fetches the file of that release for this system. One `UpdateSays`
comes back. Stable is found through `releases.atom`, because GitHub's "latest" leaves out every 0.x; a release without a list is not signed yet, and
the next one counts. The daemon checks the signature (`yobu.store.signed_by`) before it reads the list, and the file (`is_file`) before it is used.

`state` (`UpdateLook`): "" nothing asked yet, `asking`, `current`, `offer`, `fetching`, `ready`, `going`, `fault` with one of `UPDATE_FAULTS`. The shelf
only says `update {"action": look | check | get | asked | seen}` on its own channel, and hears `update` events, with the source `dot` while the
button for the settings is to have one. What has to outlast a start is in `updates.json` in the state folder (`Kept`).

**When.** By itself only with `updates.automatic`: a day after the last answer, not in the first two minutes, and after a failure in five minutes, then
twice as long each time, up to six hours. It installs at `AT_REST`, when nothing has happened for ten seconds, no shelf is connected, nothing is
on its way (`update_busy`), the history is on the disk, and what is on the clipboard is a clip: a restart would lose the rest. A build that did not
start is not tried again by itself (`broken`).

What was found more than ten minutes ago is looked up again before it is fetched (`STALE`). Each download has a file of its own (`part_path`), and only
the daemon gives it the name that is installed, after its check.

**How.** `kept.going` is written first, and whoever starts next compares it with its own build: that is how it knows whether it worked. The new one
leaves it there for two minutes (`SETTLED`), so that the old one knows also of a version that ends later. `started` and `full` in the folder
`update` say how far it came. A build that was started is `broken`, and so is one that came to nothing twice (`failed`), unless the disk was full.

- Linux: a unit of systemd runs `yobu install-update`, outside of the daemon's sandbox and beside it. It checks all of it again, unpacks, asks the new
  `yobu` for its version, and runs the new `install.sh update DIR`, which keeps every file that it replaces. If the restarted daemon does not say the
  new build in 40 s, or ends three times, `install.sh back DIR` brings the old files back. Only when Yobu runs from `~/.local/bin` (`update_way`).
  Before the first file is replaced a unit is there, `yobu-mend.service`, which does that at the next sign-in; `install.sh done DIR` takes it away.
- Windows: `Yobu-Setup.exe quiet` does the same with the files that it has renamed to `.old`, and `RunOnce` has `Yobu-Setup.exe mend` meanwhile.
- A Mac, or a package: Yobu only says that there is a newer one (`way` is `mac` or `packages`).

The clip that was on the clipboard goes there again (`held`), and the page About opens again if that is where it was asked for (`back`).

**To test it** `scripts/e2e/update.py` has a made-up GitHub and made-up keys, which it writes over the points in a copy of the programs.

## Settings: `config.toml`

- **One question, one function**: `Config.link_previews(c)`, whether copied links may be looked up, `Config.x_pictures(c)`,
  whether FxTwitter may be asked for the pictures of X posts, and `Config.image_search(c)`, whether copied pictures are
  looked into. Everybody who wants to know asks these.
- Copied pictures are looked into for text (`vision.ocr_enabled`) and for things (`vision.object_detection_enabled`). The settings
  have one switch for both: it is on only when both are (`VisionConfig.whole`) and turns on both. With one of them the
  daemon looks for that, and the line below the name says which it is (`about_page`).
- Keys of older versions still say what they said: `Config.parse` takes them over, so nothing that somebody switched off
  comes on by an update. The next save takes them out of the file (`LEGACY`). `plugins.enabled` is the exception: it stays
  until the row of Emoji in the history file has it (`had_plugins_off`, and `taken` of `Config.save`).
- **`[clipboard] enabled = false`**: not a byte of a copy is asked for (`App.copies`), and no clip is handed out
  (`App.withheld`). `App.turned` ends what comes in and what waits for the lens or to be judged, deletes the previews and
  tells the shelf `sources`; what waits stands in the history file, stays covered, and goes on when it is on again. What is on
  the clipboard at that moment is not taken. The switch does not need the keyring: when the key comes while it is off, nothing
  is taken over from memory and nothing is looked through. Both functions above say no then too, so a page of the settings
  shows `providers.url_preview.network` and `vision` themselves.
- **A config.toml that is there and cannot be read** may say that the clipboard is off. So nothing is copied until it can
  (`App.unread`), at the start and after a broken edit alike; the clips that there are can be used, and the other settings stay
  as they were. `status`, `query` and the tray say why.
- `[search_all]` says who takes part in "Search all" and in which order: see "Search all: the types". The daemon has no use for it.
- The daemon looks whether the file has changed before every copy and every request that depends on it (`App.refresh`). It does
  not watch it.
- Clips whose time is over go when a new one comes, and when the shelf was opened, once a day (`App.shelf_opens`).
- Image analysis always waits while the shelf is open.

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
                                                      // be read. The wallpaper's colours stay as they are; only for
                                                      // .Allow and .Change, which are about plugins, weak words move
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

## Plugins: `sources.blood`, `allow.blood`, `folder.blood`, `runner.blood`, `abilities.blood`

- **An install** is a row of the history file with a number (`plugin`), which is never used again, and a `turn`, which goes up with
  every Allow, switch, replacement and removal. The shelf sends both with everything it means, and `App.install` finds the row or says
  "This plugin changed. Look again." Nothing goes by an id alone but `yobu show NAME`. First the turn goes up, then
  `stop_ability` ends what runs, so whatever comes later of the old one counts for nothing.
- **States** of a row of `plugins`: `new` (never allowed), `on`, `off`, `broken` and `old` with a sentence in `why`. `changed`: other files
  lie in the folder than those that go on running. `name` is `folder/ID` or `yobu/ID`, and "" when nothing can be asked about it: there
  is no usable `plugin.json`, or another folder has the same id. Such a row is called `Folder “NAME”` (`folder_title`): the name of a
  folder is somebody else's word, and never stands where a plugin's name does. One that cannot be shown is "A folder with an odd name".
- **Reading** (`App.read_on`): one folder in each round of the loop, so that nobody waits for all of them, at most 64: when there are
  more, `why` of the answer to `plugins` says so in a sentence. The folder that an install was allowed from (the option `folder` of
  its row) comes first, so no other one takes its id or its place. `read_files` opens
  the folder and then its files from there without following a link, reads each once to the end, and is the only way in. A `plugin.json`
  goes through `yobu-plug` (`App.send` with `Errand.Card`); as long as its bytes are the same its answer is kept, and so is what was said
  of a list (`flaw_once`). `plugins` and `plugin_look` always read anew.
- **Names that look like Yobu's** (`alike.blood`): a letter counts as every Latin one that it looks like, a letter without such a row as any
  but only a few of them, and a whole word has to read as the other. An honest name in another script stays free. A letter of
  Greek, Cyrillic or East Asia that is in no row, or a picture, counts as any letter only where no other such one is beside it. In
  the names of groups (`Alike.loose`) an l is no i, a word without Latin letters is none of ours, a number of two digits or more
  is a number, and "yobu" has to be a word of its own. A word also begins inside of what stands together: at a sign or a digit
  and behind it, where capital letters begin or end, and where the script changes (`letter_kind`). A sign that looks like a letter
  can be that letter or nothing: `|All|` is All. All groups are judged, each by its first 36 characters (`SHORT`).
- **`App.send(ask, errand)`** runs one plugin at a time, in the order they were asked for. The answer comes to `App.arrived`, never before
  `send` has returned. Timer slot 8 and token 7 are its own.
- `plugin_look {"name":"folder/ID"}`: `yobu.base.PluginLook`, then the bytes of a list. `look` is a random number that is good for one
  `plugin_allow`; 0 when there is nothing to allow: a `flaw`, or these files are allowed already. With "" the page was closed. `warns` says
  what is another than in the plugin that was allowed: its name, its author, its folder, an older version, or a name like that of a
  plugin that is there; and before the first yes, which other folder has the same id (`Seen.twin`). A folder's name stands in such
  a sentence between “ and ”, and only when nothing in it could be taken for the end of that (`shown_name`).
- `plugin_allow {"look":N,"digest":"..."}`: stores the bytes that were read for the look, not what lies there now. First the images go to
  `allowed_dir()/DIGEST` (`lay_out`: written beside, synced, read back, renamed), then the row is written in one step. When either
  fails the old install goes on as it was.
- `sources`: `yobu.base.Sources`: what is on, by its number, `tools` for clips, and `news`, which `plugin_told {plugin}` ends. The event
  `sources` says that it is another one now. The clipboard is `{"plugin":0,"turn":0,"name":"clips"}`. Before two or more of them stands
  "Search all", `{"plugin":-2,"turn":0,"name":"everything","number":0}`.
- `source_data {plugin, turn, digest}`: `yobu.base.SourceData`, then the bytes of the list; none when `digest` is still the plugin's.
  For applications see below.
- `action {"id":"12","action":"open","value":"start"}`: on this channel alone the daemon has the link opened itself, and answers without
  its address, `{"action":"open","activated":12}`, once systemd says that it started. Without that value, and to everybody else, it gives
  the address back as before: `yobu open` opens it in the terminal of whoever typed it.
- `entry {plugin, turn, value, action:"copy"|"paste", digest}` makes `value` the clipboard (`App.give`) without a clip, and counts it. Counts go by
  the first 16 bytes of the BLAKE3 of the entry's text; `digest` has them when `value` is one of its skin tones.
- `run {id, plugin, turn, action}` starts a text tool on a clip and answers `yobu.base.RunStart` at once; the event `ran {run}` says that it
  is over, whatever came of it. There is one run at a time, and a new one ends the last (`made_drop`). `App.make_on` goes on by a millisecond in
  each round of the loop: the text is looked through for secrets, then the tool has it, then its answer is looked through for secrets, new
  hosts and addresses, and all of these are stored before anybody sees them. `App.made_fits` is asked before each step: any of the clip,
  the plugin and its action may be another by then. `run_result {run}`: `yobu.base.RunResult`, then the text of the clip and the answer, or the
  sentence that says why there is none. `run_end {run, action: "paste"|"copy"|"drop", active}`: only now it becomes a clip, unless it
  is the text it was made from; `active` says that the person has uncovered an answer that looks like a secret.
- `plugin_switch {plugin, turn, active}`, `plugin_remove {plugin, turn}` (never what comes with Yobu), `plugin_option {plugin, turn, "action":"tone",
  "value":"0" to "5"}`, `plugin_forget {plugin, turn}` (the counts), `plugin_failed {plugin, turn}` (three in a day switch it off),
  `host_forget {"value":"page.test"}`.
- **What comes with Yobu**: `load_ours` takes it when its files have the digest in `SHIPPED`, and only then reads its `plugin.json`
  itself. Its row is written when somebody first asks. A list has no page to allow, and starts off when an older Yobu was told
  `plugins.enabled = false`; while config.toml cannot be read it waits. **One with code is off until the person has said yes**
  (`App.unseen`): its state is `ask`, `plugin_look` and `plugin_allow` are those of every plugin, and until then it is no source and
  answers nothing. The yes keeps the sentences and no files (`Store.say_yes`), because Yobu was built for these. A newer Yobu that says
  the same of it goes on; one that says something else asks again.
- **Without the wall** (`Wall`, tried with the least image there is, at most once for each reading) no `plugin.json` is read, so nothing new can
  be allowed, and `plugins` has `"sealed":false`. A list that was allowed goes on.
- **While there is a history file that cannot be opened** plugins are those of the memory; `App.sweep` then leaves all copies where they are,
  because they may belong to that file.
- **A new ability**: a case in `yobu.base.Ability`, what it needs in every `match` of `abilities.blood`, and its sentences in `says`.

## Applications: the types

They are in `pkg/base/plugin.blood`. Nothing outside of what reads and starts applications (`apps.blood` and `start.blood` of the
daemon, `icon.blood` of the lens) may say "desktop file": an id is a text without a meaning, so that the same types do for other systems.

- **The answer to `source_data`** is that of every source, with two fields more. The list is of the usual form, but the daemon writes
  it: a line is `ID⇥name⇥other words⇥heading`, so `List.text` is the id. `uses` go by `List.digest` as everywhere; `times` is a
  place there, 1 for the one that comes last, by how often and then by when they were started.
- `SourceData.digest` stands for the list and the files of all applications in it. The shelf hands it back as `digest` when it
  asks again. `SourceCard.digest` is that of the plugin and says nothing about them. A list has no `digest` here.
- **No bytes** mean one of two things: `digest` is the one that was handed over, and the list is the same; or it is another
  one, and there is no application at all (`SourceData.is_bare`). `List.read` takes no empty list, and who asked again would ask for ever.
- `SourceData.apps` has an `AppCard` for each line of the list, in its order. It comes with every answer, also without a list,
  because windows open and close, and a file of the system can come behind one of the person. So the cards are replaced each
  time, and what a card did when it was drawn has to be kept with the drawing.

| `AppCard` | |
|---|---|
| `note` | what it is, in one line, or "" |
| `icon` | the word for its picture: a name or a whole path, or "". The shelf hands it to the lens (`PreviewAsk.name`) and does nothing else with it |
| `digest` | BLAKE3 of the path, a zero byte and the bytes of the file, as 64 small letters and digits. `start` gets the drawn one back |
| `own` | 0; 1 "changed by you": a file of the person stands before that of the system; 2 "only in your own folder" |
| `windows` | how many are open: "Open", "2 windows". 0 also when nobody can tell |
| `window` | what the desktop calls the window, when there is exactly one, else "" |
| `acts` | what else it offers, in its order: `AppAct { id, title }` |

- **Limits**, which the daemon keeps and the shelf may count on: `note` and each `title` are one line of 200 bytes at most with nothing
  in it that cannot be seen; `icon` and `AppAct.id` have 1,000 and 200 bytes at most, no `title` is empty; there are 16 `acts` at most. All
  `apps` of an answer are 4 MB at most, because the shelf hangs up on 16; one that has no room is left out with its line.
- **What a card does is one value**, `AppDeed`: `AppCard.deed` says what Enter and a click do, with Ctrl it is `.Start`, and an entry
  of its Actions is `.Act(id)`. The words on the card come from it, it is kept with the drawing, and the drawn one goes to the daemon.
- **`start {plugin, turn, name, digest, action, value}`**, on the shelf's own channel alone: `name` is the id, `digest` that of the drawn
  `AppCard`, `action` and `value` are what `AppDeed.asked` makes of the deed and `app_deed` reads again:

| `AppDeed` | `action` | `value` | |
|---|---|---|---|
| `.Go(window)` | `go` | the window | goes there while it is still one of this application, and never starts anything instead |
| `.Start` | `start` | the activation token or "" | starts it, whether it runs or not |
| `.Act(id)` | `do:ID` | the same | starts this action |

The data of its answer is null. It fails with `APP_CHANGED`, `APP_FAILED`, `WINDOW_GONE` or `ACTION_FAILED`, sentences for the card, or
with what every request about a plugin can say ("This plugin changed. Look again."). After any of them the shelf asks for the source again.

## Applications: what the daemon does

**Reading** (`pkg/daemon/apps.blood`), at every `source_data` of a plugin with `apps`; nothing is watched, kept or read ahead. For 160
applications the answer is there after some 4 ms, and the memory for it is given back.

- **Where**: `applications` in `$XDG_DATA_HOME` and in each of `$XDG_DATA_DIRS`, and folders in it, three deep. The first file with an id
  counts, **whatever it says**: hidden or broken, it takes the application away. A file is opened once, without waiting and through a
  link too, looked at behind its descriptor and read from it: a plain file of at most 256 KB; 5,000 of them and 16 MB in all. A folder counts once, whatever leads
  there, and there are 1,000 of them at most: links can lead round. What is more than that is left out, and nothing says so.
- **The person's own** is what lies in `$XDG_DATA_HOME`, and in any other of the folders that is below `$HOME`.
- **Left out** is what says so (`Hidden`, `NoDisplay`, `OnlyShowIn`, `NotShowIn`, another `Type`) and what could not start: no `Exec`,
  one that cannot be read, a program that is not there, a terminal needed and none there. An action of which that is true goes alone.
- **What is seen** is one line without a character that cannot be seen or that turns the writing, cut at 200 bytes. A file that would
  break the list is not in it.
- **The windows** come from Hyprland, once here and once at `go`. A window belongs to an application when its class, or the first one
  it had, is the id or `StartupWMClass`, in letters large or small, and no other application claims that class.
- **The question** (`apps_question`): how many, then of each the name, the other words and the kinds, each with its length in front, all
  u32 LE, up to 1,000,000 bytes. This one function makes it, and it gives the code nothing else: no id, path, window or count.
- **The answer** (`apps_answer`), of the kind `E`: how many headings, at most six, each with its length; then a u32 for each application,
  `number | heading << 16`, heading 0 for none. The headings have to be like those of a list. Anything that does not fit, or a number
  twice, and all of it counts for nothing: "The plugin's answer is broken.", which counts as a failure of the plugin.
- **What the code leaves out stands behind the others** (`lay`), without a heading: it can hide nothing. The heading `-` of a list means
  that there is none from this line on.
- `uses` has the places in the order of the store, the last one with 1, so one number says how often and when.

**Starting** (`pkg/daemon/start.blood`):

1. The id is looked for again by the same rules, and the digest *of the bytes read now* has to be that of the drawn card
   (`desk_now`), else `APP_CHANGED`. All that follows uses these bytes; the file is not opened again.
2. `exec_words` takes the line apart: the escapes of the value, the quotes, the field codes. There is no shell, and the words are never
   put together again. A line that the specification does not allow starts nothing. `DBusActivatable` is not looked at.
3. With `Terminal=true` there stand before them: `xdg-terminal-exec`, or `$TERMINAL -e`, or the words of an application that is a
   terminal, the one started most. The first that is there.
4. The program is looked for in `PATH`, and systemd gets its whole path.
5. `StartTransientUnit` of the person's systemd, `app-ID@RANDOM.service`, with the properties in `app_unit` **and no others**. The
   environment is that of systemd, with the activation token. So an application has none of the daemon's limits and goes on without it.
   In the journal stand only what goes wrong and what the program itself writes. `no-env-expand` keeps systemd from filling in `$HOME`.
6. `Subscribe` and a match for the `JobRemoved` of this unit go out before the call and are taken back after it. Only a signal of who
   answered the call counts. `done`: it is counted, and the shelf gets its answer. Another word, no bus or a no: the sentence. **There is
   no second way**: nothing ever starts inside of Yobu's own service. After 3 s without a word (timer slot 3) a call that was accepted
   passes for a start and is not counted.
7. One at a time. The shelf's next request waits for the answer; another start from elsewhere fails.
8. `go` asks for the windows again: the drawn one has to be there and one of this application. It is not counted.
9. When a layer goes, Hyprland gives the keyboard to the window below the pointer, also when a new one that floats has just come. So a
   quarter of a second after a start (timer slot 12, `parse_missed`) the daemon looks once: a new floating window of this application on
   the same workspace gets the keyboard if one from before the start has it.

`scripts/e2e/apps.py` tries all this with made-up applications and a made-up systemd, and `scripts/e2e/nosy` is a plugin that looks for
what it must not get. After a change of the call, run `scripts/start-check.py` by hand: it asks the real systemd for the same
properties, to start itself, and compares what it is then with what systemd starts for others.

## Search all: the types

One search over all sources that are switched on, in a place of its own. The daemon has a card for the place and counts clips, and that
is all it knows of it. Who takes part and in which order the shelf reads in config.toml. The row and the page of the settings ask the
same functions for it, `pkg/base/search_all.blood`.

- **The place is a source without cards of its own**: `search_all_card()`, the first in `sources` when two or more others are switched
  on, whether they take part or not. With one or none it is not there. Its `plugin` is `ALL_OF_THEM` (-2), which no install ever is:
  above 0 is an install, 0 the clipboard, and -1 is nobody (`App.here`). It has no `turn`, no `number` (its key is Alt+A) and no `ability`.
- **A card in its row says itself which source it is from**, by its id as everywhere: a number is a clip, `e:PLUGIN:TURN:LINE` an entry or
  an application. No id has -2 in it, `Item` has no field for this, and there is no request for it.
- **`total`** in the answer to `query` is for the tab of the clipboard; the shelf counts the hits of lists itself. It is there only when
  `count` asked for it. For one letter and 4,000 clips the number takes 1.2 ms, as long as a word a tenth of that: 24 clips with it are
  some 0.8 ms slower than 100 without it. When fewer clips came than were asked for, that is the number and nothing is counted.
- **What is typed there goes to nobody but the daemon**, which looks through the clips with it; lists and applications are searched in
  the shelf. `scripts/e2e/everything.py` counts the starts of `yobu-plug`: one for each plugin for applications when the shelf opens
  there, none for a letter. `scripts/e2e.sh measure` prints how long a letter takes in 4,000 clips; 7.6 ms is the limit.

| `[search_all]`, `Config.search_all` | Names, as `SourceCard.name` has them: where from, then the id |
|---|---|
| `order` | who gets the first turn, and so on. Whoever is not in it comes behind, by the number in the bar |
| `without` | those that are switched off there |
| `with` | those of the `locked` ones that are switched on there |

A name stays the same over updates, and the same id from elsewhere is another name. One that is switched off in Plugins, or not there
any more, keeps its place for the day it comes back. Each list has 256 names of 300 bytes at most, without control characters; when
there would be more, `put` and `turn` leave out names without a row first. As with every setting, a file that breaks this is not
read at all, and then nothing is copied either. So the page changes the three only through these functions:

| `there` is all of `sources`, as the daemon gave it | |
|---|---|
| `SourceCard.searched_here(c)` | whether its hits can stand there at all: the clipboard, lists and applications, which are searched on this computer in what is here already. A new ability has to say so there; the place itself is none |
| `SearchAll.rows(there)` | the rows of the page: everybody who can take part, in the person's order |
| `SearchAll.has(c)` | the switch of the row, and whether it takes part |
| `SearchAll.taking(there)` | those that take part, in the order of their turns |
| `SearchAll.put(there, name, to)` | moves a row to the place `to` among the rows, where it is then. Beyond the last row is the last |
| `SearchAll.turn(there, name, on)` | the switch was used |

- **`SourceCard.locked`** is for a source that may have to be unlocked for each search, as a vault of passwords. It has a row like the others,
  but its switch is off until the person turns it on there (`with`). No ability of today sets it, and the daemon never does.

## Lists: `yobu.base.List`

What a plugin without code offers. `docs/LISTS.md` has the format for authors, `pkg/base/list.blood` every limit.

- `List.open(path)` or `List.read(bytes)` takes the file whole or fails with a sentence that has the line and nothing of
  the file in it. Only the entries and their words are kept, about 1.5 times the file; reading takes some milliseconds.
  Whoever opens one lets it go with its tab, and calls `malloc_trim` after both.
- `List.search(typed, group, most)` goes through the whole list and gives entry numbers for `text`, `name`, `group` and `tones`,
  only of one group unless `group` is "". With nothing typed it gives the whole list in its order. The entry whose own text
  was typed comes first, in whatever skin tone.
- **`List.plain(i)` says whether a card can show the text as it is.** When it says no, or when the card has to cut the
  text, the first Enter opens the full view and only that pastes: a list of somebody else can hold `command`, a line
  break and a harmless line, and the command runs in a terminal without anybody pressing Enter.
- `List.tones(i)` has no entry, 5 (light to dark) or 25 (20 mixed ones of two people after them). The reader made sure
  that the five are the text in these tones. The card shows the one that gets pasted.
- `List.used(uses)` takes what `source_data` says was used. An entry is counted by `List.digest`, the first 16 bytes of the BLAKE3
  of its own text, also when what was taken is a tone of it. `was_used` counts one more.
- Only for the emoji: `Fonts.hide_undrawn(list)` in the shelf takes out what the installed font has no picture for, and
  the tones of an emoji when only they are too new. It takes about 2 ms, once, after the fonts are there (`await`) and
  before the tab is drawn. It asks HarfBuzz, not pango: pango looks at the picture of each glyph that it places, and for
  the whole list that kept the font in memory, 11 MB, as long as the shelf lived.
- `pkg/base/built.blood` has every emoji that Unicode builds with characters that cannot be seen. `scripts/make-emoji.py`
  writes it together with the list, so both are of the same Unicode version.

## Plugins: `yobu-plug`

A plugin is an **image**: machine code made from Blood, without a system call in it and without a library. The same
program lays every image, whoever made it, and it has three forms:

| Command | For | In and out |
|---|---|---|
| `yobu-plug STARTER` | a `plugin.json`; reading one is a part of the program and needs no image | as `once` |
| `yobu-plug once DIGEST STARTER` | an action, or applications to be put in order; a new process each time | descriptor 0 the question, 1 the answer, 3 the image |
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

- Question: two lengths as u32 LE, then the name of the action and the text. For a `plugin.json` the name is empty, for
  applications it is `apps`, and what follows is no text (`Ask.apps`).
- Answer: the length of what follows as u32 LE, `T` and the text, or `F` when the plugin says that it cannot, and exit
  code 0. Of a `plugin.json` the text is its fields: id, name, by, version, about and icon, each with its length in front
  (u16 LE), the icon empty when there is none; then a byte that says what the plugin does, and that. 1, a list: its file.
  2, actions: a byte that counts them, and of each its id, its label, a byte that counts its kinds, and those. 3, looks:
  the clips they are for, and the names, counted in the same way. 4, applications: nothing more.
- For applications it is `E` in place of `T`, 32 KB at most, and does not go through the door for texts: `Reply.Apps`.
- `N` instead of `T`: the `plugin.json` has a `yobu` or a `door` above 1, or `command`, `mcp` or `secret`. Then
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
system: that is what the wall of each system does.

**The kit** (`kit/`, `pkg/daemon/kit.blood`): `yobu plugin build` lets Blood translate the code, links it with
`kit/image.c`, which says "there is none" to everything that Blood's runtime asks a system for, and packs the result.
The files of the kit are inside `yobu`. `door.blood` is written anew from `plugin.json` each time; for applications it is always the
same, `plugins/apps/door.blood`, which with its `package.blood` is a file of the kit as well. `kit/clang` stands
between Blood and clang and takes three things out of what Blood wrote; it says which.

**The digest of a plugin** (`yobu.base.digest_of`, `yobu plugin digest DIR`) stands for all its files: `plugin.json`, and
`items.tsv` or `x64.img` and `arm64.img`. It is the BLAKE3 over, for each file in the order of the names, its name, a zero
byte, its length (8 bytes, LE) and the BLAKE3 of its content, as 64 small hex digits. Not to be confused with `DIGEST`
above, which is that of one image. A folder with any other file, or a link in it, has none.

`scripts/e2e/plug.py` tries all this with `scripts/e2e/hostile.c`, an image that knows how the program is built.

**On a Mac** the daemon starts the same process in the same way, and `native/mac.c` is the program: only macOS 14 and later on
Apple's chip, and no `awake` yet. The order before the first instruction of the image is part of the wall there, too:

1. No core file, one second of work, no debugger; descriptors 0 and 1 are pipes or sockets.
2. The image is copied, its digest taken of the copy, its pages checked, and laid out: code can be run and not written, data the other
   way round. Below the stack lie 64 MB of nothing.
3. Every descriptor but 0 and 1 is closed. Whatever crashes ends the process at once, by the kernel's own way back and not a library's.
4. It has the parent that it was told.
5. For an image: every piece of memory that is not the image's, the stack's, or the last page of this program's code is written down.
   For a `plugin.json`: Blood's code runs once, because its first call asks for memory.
6. The rules of `pkg/daemon/native/rules.h` go up. They are those of macOS' sandbox, which can also name calls: read, write, end and give
   memory back stay, of the Unix half of the kernel, and none of Mach. The daemon has macOS translate them once (`RULES`), since that
   takes longer than all the rest.
7. What was written down is given back, two calls that must fail do, and only then comes `W`.

`scripts/e2e/plug_mac.py` tries every call of both halves, each kind of crash and each piece of memory, on a Mac. A step that is changed
is changed there as well.

## Rules for the code

- Toolchain is pinned to 0.0.26. Every gate uses `BLOOD_QUERY_V2_COLD=1` (all from the source, nothing remembered) and
  `BLOOD_TOOLCHAIN_AUTO=0`: `blood check`, `blood lint` of `pkg`, `kit` and `plugins`, `blood test`, `blood build`. The tests of the
  daemon and of `yobu.looks` start the real `build/yobu-plug` with the plugins in `build/test-plugins`: `scripts/build.sh` and
  `scripts/build-test-plugins.sh` come first. `scripts/test-plugins.sh` runs the tests of the plugins that are no part of the workspace.
- `main` has no `fails`: handle every failure. An uncaught failure prints the name of its type to the journal.
  Never put clipboard text, search text, paths, titles or keys in a failure value or a log line.
- A trap ends the process. Bound every size and index that comes from outside; use `.get`, `std.num.clamp`,
  `wrapping_*`. `std.SecureMap` for keys from outside.
- C keeps no Blood pointer past the call. If it must, `defer keep(v)` with `priv fn keep<T>(_v: T) {}`.
- Compiler bugs to write around: `v[i] + f()?` skips the bounds check (#3996); `f(v, g(mut v))` sees the change (#917);
  `x += f(mut x)` loses a write (#1215); `let p = v[i]` then writing changes a copy (#649).
- `{ NAME }` in a pattern always makes a new local, also when there is a `const NAME`: write `{ NAME: NAME }` to compare.
- Tests use made-up data, `std.r#test.TempDir` and private sockets. Never the live clipboard, database, keyring,
  `$XDG_RUNTIME_DIR/yobu`, or the live Wayland session.

## `yobu.base`: what a plugin changed

All of it is pure, needs no service and runs on any thread.

```
unseen(c: u32) -> bool, turning(c: u32) -> bool     // the one list of characters without a look; those that turn the writing
next_unseen(t: str, at: u64) -> Option<(u32, u64)>  // the next one and where it stands; not tab, LF, or CR before LF
let_in(original: str, answer: [u8]) -> (str, Vec<str>) fails { Fault }   // the door: the text and the hosts that are new
url_host(text: str) -> Option<str>                  // what a link is, for capture, previews and the door alike
next_address(t: str, at: u64) -> Option<Address { from: u64, to: u64 }>, new_hosts(original: str, answer: str) -> Vec<str>
changes(original: str, result: str) -> Changes { places: Vec<Place>, line: Vec<Bit>, large: bool, unseen: u64 }
Changes.full_view(c) -> bool, line_text(line: Vec<Bit>) -> str
Place { a, a_to, b, b_to: u32 }, Place.is(p, original, result) -> Change { Blank, Case, Other }
Bit { voice: Voice { Yobu, Text, Sign }, text: str }
```

Outside of the places both texts are the same byte for byte: they are all that has to be marked. A `Bit` that is `Text`
or `Sign` comes from a text and never looks like a sentence of Yobu. The search has a fixed number of steps (`STEPS`);
when they run out, what nobody compared is one place and `large` is set. After a change in these files run
`scripts/changes/check.py`: it works out places, hosts, sentences and refusals of random texts once more, in Python.

`new_hosts` reads a link as a browser does: the host stands behind the last `@`, `%2e` in it is a dot, and a tab or line
break in it is left out when a sign and a name with a dot follow (`https://a.test⏎.evil.test`; a word that follows is the
next word). Parts in front of an `@` are in the list, too: somebody may copy only those. The line names every new host and
every part that a link lost, 16 at most, so it can be long: whoever draws it cuts nothing off without a sign that there
is more. Of several changes it shows one or two and counts the others, and all are in `places`.

At worst `changes` takes 2 ms for 1 KB, 3 ms for 4 KB, 8 ms for 64 KB, 40 ms for 1 MB and 0.2 s for an answer of 4 MB, so
it must not run while something moves: the shelf does it when the result comes, while the menu stands still and waits for that. `let_in` takes up to 0.15 s for a hostile answer of 4 MB and `new_hosts` the
same: never on the thread that serves clips.

## `yobu.store`: what the daemon calls

One owner, one thread. Every failure is a `yobu.base.Fault` with a fixed sentence. Times are epoch seconds, passed in.

```
pub linear struct Store
Store.open(path: str, key: [u8]) -> Store          // 32 raw bytes; refuses without an active cipher
Store.memory(why: str) -> Store                     // no key: in-memory, `why` becomes the warning
Store.close(move s)
Store.memory_only(s) -> bool, Store.warning(s) -> Option<str>
Store.insert(mut s, c: Capture, cfg: Config, now: i64) -> Inserted { id: i64, fresh: bool, rest: u64 }   // dedupe, then retention if fresh; a text is judged up to `rest`, 0 is all that is needed; c.theme comes back as metadata.theme
Store.look(s, query: str, kind: str, limit: u64, now: i64, images: bool) -> Vec<Item>   // complete items: actions, icons, the beginning of the text as it was copied; without `images` nothing that was read in pictures
Store.query(..)                                     // the same with `images`
Store.tally(s, query, kind, now, images) -> u64     // how many `look` finds, 1000 also when there are more
Store.kinds(s) -> Vec<str>                          // the kinds that there are clips of, and `favorite`
Store.payload(s, id: i64) -> Option<Stored { mime: str, kind: str, bytes: Vec<u8>, created: i64, sensitive: bool }>
Store.touch(s, id, now)                             // copied again from history: created_at and updated_at = now
Store.set_favorite(s, id, on, now), Store.rename(s, id, title, now)
Store.place_behind(s, id, after: Option<i64>)       // among the favorites, `.None` is the first place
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
Store.put_away(mut s, id), Store.bring_back(mut s, id) -> str   // covered without being a secret, and that taken back: its kind
Store.harmless(mut s, id) -> i64, Store.cover(mut s, id)   // what the rest of its text is; when it was copied, if its language is worth a look
Store.counts(s) -> Counts { items: u64, bytes: u64 }
Store.sound(s) -> bool, Store.trial(s, now), Store.again(mut s), Store.afresh(mut s), Store.leave(mut s)
Store.mend(mut s, sure: bool) -> Loss               // `sure`: also when the disk fails to read, which is DISK otherwise
Store.aside(s) -> Option<i64>, Store.age(s, now), Store.drop_aside(s)    // `yobu.db-damaged`: since when, its end, away with it
damaged(why: str) -> bool                           // whether a Fault with this sentence is the fault of the file

// Plugins (`plugins.blood`)
Plugin { plugin, turn, origin, id, number, enabled, allowed: Option<str>, card, digest, allowed_at, told, failed, failed_at }
Store.plugins(s) -> Vec<Plugin>                     // the rows, no files
Store.plugin_files(s, plugin) -> Option<(Vec<u8>, Option<Vec<u8>>)>, Store.plugin_images(s, plugin) -> Vec<FileLine>
Store.allow(mut s, p, manifest, body, images, now) -> (i64, i64)     // all of it in one change: its number and its turn.
                                                    // `p.number` is 0, or anything else for a source, which gets a place
Store.come(mut s, id, enabled, allowed) -> i64      // the row of one that comes with Yobu; `allowed` "": a list, so a source
Store.switch(mut s, plugin, on)                     // on: its failures are forgotten; as it is already: nothing changes
Store.told(s, plugin), Store.remove_plugin(mut s, plugin), Store.failed(mut s, plugin, turn, now) -> u32     // 0 for an old turn
Store.option(s, plugin, name) -> Option<str>, Store.set_option(s, plugin, name, value)
Store.entry_used(s, plugin, entry: [u8], now), Store.uses(s, plugin) -> Vec<([u8; 16], u32)>, Store.forget_uses(s, plugin)

// What plugins made (`marks.blood`)
Store.marked(s) -> bool                             // false until a plugin made anything: then nobody has to ask the rest
Store.insert_made(mut s, c, config, now, by: str) -> Inserted        // the clip and its mark in one change
Store.remember(mut s, addresses: Vec<([u8; 16], str)>), Store.remember_hosts(mut s, hosts, name, now)     // `yobu.base.link_key` of each, and its host
Store.quiet(s, address, host) -> bool, Store.hosts(s) -> Vec<Host>, Store.forget_host(s, host)            // with the host go its addresses
Store.silent(s, id, url) -> bool                    // whether the link of this clip is a plugin's: ask before it is looked up
Store.shut(s, id, url) -> bool                      // whether it is not opened either; Store.note_shorter(s, id) for one that is
Store.learn(mut s, from: Store)                     // the hosts and addresses of another history too
```

The number of a plugin is never given out twice: the highest one stands in `sqlite_sequence`, which `Store.fill` copies too,
and in memory they begin at 2^40. After damage a plugin is there with its files or not at all; one that is gone has to be
allowed again (`Loss.plugins`). When a page with marks is damaged and a plugin that is not Yobu's own was ever there, nobody
knows which links were its: every link that had its mark on that page counts as made by a plugin without a name (`Loss.links`).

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

An older file gets the tables that it lacks when it is opened. If a free page of it is damaged they may find no place: then it
opens without them and is not `sound`, so `mend` follows, which passes over a table that is not there (`Db.older_than`).

In the daemon, whatever uses the store because of a request, a copy or a timer goes through `App.answer`, `App.tried` or
`App.surely`: on a fault that is `damaged` they call `App.mend` and try again. The first time within ten seconds that only
opens the file again (`afresh`), the second time it calls `Store.mend`. Only `damaged` may lead there: a full disk, a lock or
too little memory costs the one change. When `mend` fails, the old file stays in use as long as `trial` can list it, and the
next attempt is ten minutes later; otherwise, or when `App.surely` still cannot save a copy, history goes on in memory
(`App.leave`). `App.go_back` then tries the file after 5 s, after 10 s and so on up to an hour, and `clear` opens it too.

A clip is hidden if `clips.sensitive` is set **or** its id is in `clip_covered`: every new SQL that tells secrets apart has to
ask for both. The second is for what is known only after a clip came, because changing its own row walks and writes the whole
content, 15 ms for 4 MB. No search finds or counts a hidden clip (`PLAIN` in `search.blood`), so that nobody can guess at it; the
history with nothing typed has it. `clip_covered.found` says why: 0, a long text that is not judged to its end; 1, a secret; 2, put
away by hand, which alone can be taken back (`Store.put_away`, `Store.bring_back`, the actions `hide` and `unhide`,
`metadata.away` on the card). Whoever hands the text of a clip to a plugin or looks its link up asks `Store.plain` right before.
`App.rescan` judges long texts in pieces (`piece_sensitive`, `next_piece`), new ones back to back, the history with a tenth
of the time. When a page of `clip_covered` is damaged nobody knows what it covered: every text waits again then, and a
picture without a result stays covered.

## Opening links

The daemon runs in a sandbox, so it never starts a browser. `action open` copies the item and answers
`{"activated":12,"action":"open","url":"https://.."}`; the command runs `xdg-open` with that URL as one argument, in its own
terminal. The shelf asks for `"value":"start"`: then the daemon has systemd start it, and answers without the URL.

## Sources in the shelf

What fills the row is a source: the clipboard, or a list of a plugin (`sources.blood`). `App.sources` has them as the daemon
gives them, `App.src` is the chosen one, and `App.tabs` are the tabs of that one alone. A tab of the clipboard is there when
the history has clips of its kind (`has` of the answer to `query`), and All and the chosen one always are; while the shelf is
open a new one comes in at the end where there is room for it, else with the next opening; none goes, and none moves.
`sources` is asked before `query`, so the bar is right in the first frame.

- With one source the mark of Yobu stands before the field, with two to six their icons do. When there are more, the first five
  have one and "…" has the place of the sixth; on a narrow screen it comes sooner. On a side edge the icons, or that mark, have a line of their own above the field,
  with settings and close, and the field ends where the cards do. Everything in the bar is `BAR` high.
- How deep the shelf is goes by the screen (`depths` in `spot.blood`): 28 % of its height along the top or bottom, 272 to 392, and 18 % of
  its width at a side, 304 to 396. `[size]` in `config.toml` has what was chosen instead, `across` and `side`, in steps of 4 and never more
  than half of the screen. Cards follow it: below 290 high their words are smaller and a picture stands without its measures
  (`Type.fit`, `is_small`), below 320 wide the ends of their lines say less (`is_slim`). Whatever is new on a card has to fit at every
  size: `size_tests.blood`.
- Its inner edge can be pulled (`size.blood`): the strip of 14 along it is `Spotted.Size`, above everything else on the panel. With the first
  movement the window grows once to the most that is allowed, and shrinks when the button is let go (`Stage.resize`); in between only what
  is on it changes. In every frame all parts stand moved by `Stretch.by`, and as often as that takes less than half of the time
  (`PART`) the cards take the new size, all of them before that frame is shown. Pictures are stretched meanwhile, and asked for in the
  new size once at the end (`App.renew_pictures`). Esc takes it back, two clicks are Auto. What came out goes into the settings as they are
  then (`settings_get`, `settings_update`), or through the settings window when that is open.
- `shape = "cursor"` in `config.toml` makes it a small shelf of 448 by 492 beside the pointer instead (`Form.Beside`, `beside.blood`,
  `beside_draw.blood`). `show` and `toggle` say with `x` and `y` where on the monitor the pointer is; without them it stands in the middle.
  Its window is no larger than it with its shadow, and takes clicks only where it is drawn; on Windows a click in the shadow closes it.
  It is the same row as at an edge, turned upright, with lines of 34 instead of cards: `Spot.small` has its measures, and whatever reads
  `BAR` or `GAP` of a part takes `Spot.bar`, `tab_h` and `gap`. A line is `App.draw_near`, and the ground of the chosen or pointed one
  lies below it (`App.draw_row_ground`), so it draws none itself. What a card says besides is in the last line, about the chosen item
  (`App.foot_says`); a click there means the item that was drawn. What an application offers has a box of its own (`App.lay_menu`), and a
  sheet or a question has all below the field (`Spot.over_rows`). Two things have to be read before Enter, and nothing lies over them
  here: where the entry of an application is from (`App.app_strip`), and all of what somebody else wrote (`App.line_whole`), else Enter shows it whole first.
- The small shelf can be carried (`carry.blood`): with the button down on its upper edge, or on anything above its rows and in its last line
  once the pointer has gone 6 px with it. Rows are pulled to roll, and what is written in the field to mark it. Only the margins of its
  window change, once in a frame (`Stage.carry`). Where the pointer is in a window that moves means nothing by itself, so it is counted
  from where the window was when the compositor said so: `Stage.present` asks after each such frame, and until the answer comes the old
  place counts. It stays on its screen as a whole. Esc takes it back, and the next time it opens beside the pointer again.
- Favorites have an order of their own (`shuffle.blood`): Alt and an arrow move the chosen one, and a card that is held still for 280 ms is lifted
  and follows the pointer. The others make room, and near an end the row rolls. Only at the clipboard, with nothing typed, under All or
  Favorites (`App.stars`). While one is lifted, what the daemon sends waits; Esc, or a button that is lost, puts it back. The numbers are in
  `clips.manual_order`, 65536 apart: nobody has one until the first time that a card is placed, and a favorite that comes later has 0,
  which is behind all of them. Whoever is no favorite any more loses the number. A search shows them in the same order.
- `shape = "launcher"` makes it a search field of 816 by 72 in the middle of the screen (`Form.Centre`, `centre.blood`, `side.blood`), over all
  sources unless `opens_with` names one. The first letter, the key down or another source opens it downwards to `rows` rows (4 to 10, 6 by
  itself, fewer on a low screen) with a preview of the chosen one beside them, and it stays so until it closes (`App.tall`,
  `App.wants_list`). The window is as large as that from the start and only the part that is drawn takes clicks (`Stage.take_area`); while it
  grows its lower end is a drawing of its own (`App.lay_launch`) and all parts are cut there (`App.floor_at`). While only the field shows
  (`App.is_low`) no key means a result. The caret is always in the field: Up, Down and the Page keys go through the rows meanwhile. "…",
  a right click and Ctrl+K open the menu for clips as well (`App.acts_there`). The tabs stand beside the open list of sources. The
  preview is the inside of a card (`Spot.side_card`), so what somebody else wrote counts as read when it stood there whole (`App.in_side`).
- On a side edge the shown source has the lines that its tabs fill, four to a line or three where it is narrow (`App.spot_for`). Its cards come in with them: with
  another source the lines may be more or fewer, but while one stays nothing moves (`App.tabs_seen`). A tab that has no room in the
  lines that are there comes with the next opening, and Favorites that Alt asks for take the place of the last one. All sources have
  cards of one size, also on a low screen: that of two lines.
- "…" and Alt+0 open the panel with all sources (`chooser.blood`). It lies over the row, inside of the body of the shelf, and
  moves as the sheet about a picture does; the row steps back, and on a side edge the field and the tabs, which it covers, go.
  A warning with a line of its own is not covered: the panel stands below it (`App.chooser_box`).
  While it is open every key but Ctrl+Z, the wheel and what is under the pointer are its own: whoever adds a key to `App.press` or
  a part to `App.spotted` puts it behind that. Its surface is there only while it shows. Parts that get a surface after it would lie
  over it: call `App.lift_chooser` when they are made.
- Its rows and the chosen one are kept by the numbers of their plugins (`Chooser.rows`, `Chooser.on`), never by a place in
  `App.sources`: those come and go while it is open. `App.source_of` has the place of a plugin, `AWAY` when it is not there.
  When the chosen one goes no other is chosen for it, and Enter does nothing. A pointer that only lies on a row chooses it no more
  once something is written, by a key, an input method or a paste (`App.quiet_hand`), until it moves.
- As long as the panel is more than half there, also on its way out, no card is seen (`App.note_sight`): a second Enter is not for
  the card that comes to light.
- A source without an icon that is chosen, there or with its key, takes the fifth place (`App.guest`) until another one needs
  it or the shelf opens anew. The four before it never move.
- The words that show for a moment ("Deleted Ctrl+Z" and all others) stand in the bar (`App.beside`): after the tabs, and on a
  side edge after the icons or, without room there for one line, over the end of the field (`App.note_over`): what is typed ends
  before them then. `measure_tabs` keeps what those about a deletion need, with 14 px on
  each side, from the first frame on: a field that is a little shorter, then shorter names of the tabs. Nothing moves for them.
  On a narrow screen the marks of the tabs stand closer together for it, and `icons_fit` leaves some icons to "…", three places at
  least, so that eight tabs have 32 px each. Only below some 900 px do the words lie on the last marks.
  Words that are too long for one line there take the place of the last tab as well and cover it whole, unless it is the chosen
  one (`App.note_at`). Without room there too they take two lines, and what does not fit then lies over the end of the tabs, never
  over a card or a warning.
  `App.lay_bar` fits them and a warning again when the bar gets other icons or tabs.
- Hyprland shows the last row of pixels twice when a surface is no whole number of pixels high, as with a scale of 1.6.
  So a part of the bar is drawn with `sketch_part` and `finish_part`: it has a row more then, with nothing in it, and what
  has a ground of its own ends at a whole pixel (`App.whole`).
- **What comes in late belongs to where it was asked for.** `App.here` says where that is: the opening of the shelf, the
  source, the field. Who asks for a text, a picture or an answer keeps it, and throws away what comes when `here` is another.
  `App.leave_here` is called before the source or the opening changes, when the shelf closes and when the settings open or
  close: it ends a paste on its way into the field, a half written character and a question that waits. From the input
  method only what follows the last `Stage.type_anew` counts. There are three fields (`Into`): the search, that of the settings
  and that of the panel. Each opening of the panel is a place of its own, and `App.leave_text` ends what was on its way whenever
  the keyboard goes from one of them to another; a key that is still down then repeats no more. While the shelf closes no field
  takes anything.
- `App.enter_source` takes the cards away before anything new is drawn: no frame has something of two sources. That frame
  waits up to 12 ms for the new cards (`TURN`), and the shelf goes on without them when they take longer. A frame takes as many of them
  as there is time for (`App.one_by_one`, `SHARE`), the others come with the next. The light goes on to its icon meanwhile, and
  the field keeps its width (`App.settled`).
- An entry of a list is an `Item` with the id `e:PLUGIN:TURN:LINE` (`entries.blood`): the row, the ring, scrolling and what
  was seen know only one kind, and a key for an entry of an older list finds nothing. `yobu.base.EntryRef` writes that id and
  `entry_ref` reads it, nobody else does: so a card says itself which source it is from. A list that is replaced within one turn
  uses the lines again, so the row is cleared then, and what a key does with an application is kept with the drawing. There are
  only as many as are near;
  `App.hits` has the numbers of all that were found.
- The tabs of a list are All and its six largest groups (`list_tabs`), for the emoji also Copied: that one asks the history, as the
  tabs of the clipboard do (`App.asks_history`). A list has no tabs and no cards before it is `ready`: that is when its fonts
  are there. When its uses or the skin tone changed it is searched again, and with another tone the cards are taken away first.
- **What is pasted from a card has stood on it.** `on_card` lays the text of an entry out as it is, sign by sign, and has nothing
  for one with a line break, a tab, two spaces, a line that does not end at a space, or more lines than the card has.
  Then Enter opens the full view (`full.blood`), and so it does for an entry of somebody else's list whose card was not whole on the
  screen. There a key pastes only when its end was in a frame that the compositor has shown, 0.4 s ago or more
  (`App.was_read`), and only when it was pressed anew. Whatever draws an entry keeps to these two.
- **The menu of a card** (`menu.blood`, `App.acts`) is a node of its own above the header, in every shape. `App.menu` says where it stands
  and which rows it has: the tools for the clip first, then what a clip can do. On a shelf along the screen these are two columns, else one. Only
  the applications on large cards have their Actions on the card instead. `App.tools_for` picks the tools with `yobu.base.suits`: that
  looks only at what the card has of the text, and is there to leave out what would do nothing. What a tool may have the daemon decides (`made_fits`).
- **The result of a text tool** (`made.blood`, drawn by `made_draw.blood`) stands in the full view, with its places marked (`Rows.mark`) and the line of
  `changes`. `bites` breaks that line and leaves nothing out of it. While a tool works the menu stays and takes no other key; a sentence that
  says why there is no result stands in the full view as well. `Made.asked` counts the `run`s whose answer has not come: only the last one
  counts, and a run that nobody waits for is dropped. The name of a tool in a menu has the turn of its plugin in it (`tool_name`), so a click
  means the one that was drawn.
- **While the settings are open the keyboard is theirs**, and the shelf only shows. But when it is called while another program has the
  keyboard, it is as if they were not there: it takes the keys and pastes (`App.hears`), until their window gets the keyboard back.
  Where there is room it stands beside them all the time, and is called there just the same (`App.step_in`).
- When the screen is locked Hyprland ends the shelf's grab, which is `Input.Outside`: it hides, and its field is empty.
- `news` in the answer to `sources` are plugins that were allowed a moment ago. The shelf says so once no other words show,
  and sends `plugin_told` when a frame with the whole words was on the screen.

`Pen.show_emoji` draws the emoji of a card from the picture in the font and lets go of it. cairo would keep each one for as long as
the shelf lives: after a walk through all emoji that was 75 MB, and is 6 now, more than half of it pages of the font, which
the kernel takes back when it needs the room. Fonts that draw theirs in another way still go through cairo.

`Rows.of(fonts, text, type, wide)` in `rows.blood` cuts a long text into rows, at line ends and where one is full; `draw` lays
out only those in view, and answers whether the last one was. A row that turns out wider in the font is halved then, so ask
`tall` after `draw`. It never fails, and a megabyte takes about 3 ms: the first 300 different letters are measured in the font, and
any more count as wide as they are tall. With `ends` set a tab and the end of a line have a sign of their own.

**A line begins at the left**, whatever its letters are: `Fonts.context` says so to pango. And in a text that is shown sign by sign
(`Type.exact`) every sign stands to the right of the one before it, Hebrew and Arabic letters too: else a `/ #` between two of them
reads `# /`. `lay` puts U+202D in front of each line for that, if there is such a letter, so the bytes of the layout are not those
of the text (`Text.ahead`, for the first line), and such a text can have no tints. One that has to stay on a single line may hold
no line end: pango would not keep to the order after it.

## Applications on the shelf

`apps.blood` has all that is only for them: where things stand on the card (`measure`, `stand`), how it is drawn, starting, and Actions.
Everything else of the row, the ring and the search is the same as for other sources. `App.card_kind(id)` says what a card is.

- **What a key does with a card is what was to see.** `Meant` is the card, the digest and the `AppDeed` as they were drawn. It goes from the
  slot to `Sight` with the frame, and to `Held` with a press of the mouse; `App.meant` gives it out, and nobody asks the list instead.
  An entry of Actions counts only once a frame with the Actions was on the screen, and then the one that stood there in that frame
  (`Sight.rows`, `Sight.top`), not the one that has been rolled or read there since. Once they are put away nothing on that card
  counts before a frame without them.
- **The keyboard first, then the start.** A window that opens while the shelf still has the keyboard stays behind, for good, and only fast
  programs show it. So `App.start_app` calls `Stage.give_up`: it asks for an activation token with the serial of the key or the click, lets go
  of the grab and of the keyboard, and has the compositor answer (`wl_display.sync`). With that answer (`Input.Heard`) and not before
  `App.ask_start` asks the daemon. A token that has not come by then is not waited for. It takes some 6 ms.
- Until the daemon answers (`Launch.busy`) the card says "Starting…" or "Switching…", and only Close does anything, and Escape as long as the
  keyboard is not gone. On its way out the shelf still says so. After a failure it takes the keyboard back, the card says why, and that stays until the person goes on.
- The source is asked for its applications each time somebody comes to it. `Source.old` says that a list from before is there and an answer
  on its way: no card shows then, so none changes where it is seen. When only windows opened or closed the cards are drawn again in place.
- A line of the list has the other words of an application, and `List.read_by_name` has the search count the name before how often
  it was used. `List.found_by` gives the words for "Keyword: mail".
- `Ring.more` is the button "Actions" of the chosen card, a surface of its own as what Enter does is. While that application starts it has
  only the ground, or the three dots of the card below would come to light.

## Search all on the shelf

`search_all.blood` has the row, `search_all_draw.blood` its tabs, the head of its cards and what stands there without cards. The place has
no list and asks nobody by itself. Every question about a card there ("whose is it", "is it an application") goes to its id
(`App.card_source`, `App.card_kind`), never to the source that is chosen.

**How the row is filled** (`Found`: the words, the clips, the lines of each list)

- The clipboard is asked first, for 24 clips and how many there are; the lists are searched in the shelf while the daemon works. The row
  is filled once, when everybody has answered. Until then the old one stands, and keys mean that one.
- `Found.until`: after 80 ms (`PATIENCE`) it is filled without whoever has not answered. Another question for the same words does not begin
  these 80 ms anew. `Source.late` has the tab show a clock, and nobody waits for that source again until it has answered.
- `Source.failed`: the tab has a mark, the row does not wait, and a letter does not ask it again. Coming to the place does.
- `App.in_turns` puts them in order: round after round each source gives one, in the person's order; who has none is passed over. With nothing
  typed only entries stand there that were used, and a text that is a used entry and a clip as well stands there once.
  Under its own tab a list has all of it then, in the order of its own place.
- **No card that was drawn moves while the words stay.** `App.put_all` keeps the first `Found.drawn` places, also of cards that the row has
  left behind since, and whatever is late or new comes behind them. Only a card that is gone leaves its place to the next one.
- A deleted clip stays in `Found.clips` and is left out (`App.is_gone`) as long as Undo can bring it back.
- A tab takes its cards out of what is known and asks nobody. Seven sources have a tab, five on a side edge, fewer when there is no room for
  them; the cards of the others stand under All. The width of a tab does not depend on its number. There is as much room
  before its mark as behind its name, where the number comes, so that the names have the same distance with a number and without.
- The settings open and close beside the row: `leave_here` forgets what was found (`App.got`), `leave_field_here` keeps it.
- `App.takes` is who takes part, from `SearchAll.taking`. When others do, the row begins anew.

**What a key does there** is what the card said, as with `Meant`, and one thing more: `Calm` knows since when each of the first cards, with
what it does, is to see. Within 250 ms (`HOLD`) of the first frame that shows another one, Enter, Ctrl+Enter and a number only choose it.
A click means the drawn card, as everywhere, and Actions run by `Meant`.

- A card that was at this place before with the same deed counts at once, and so does the row that is there when somebody comes. "Start" that
  becomes "Go to window" is another card.
- A key that is held down since the last card does nothing with the next one. A card that is gone is for no key at all.
- Delete is not held back: several in a row are common, and Ctrl+Z brings each of them back. Under the tab of another source Ctrl+Z puts no
  clip among the cards there, only the numbers change.
- `App.only_selects` is the one place that decides this. Outside of Search all it never says yes, so the clipboard's own keys are as they were.

**Tests**: `search_all_tests.blood` presses keys at random, with clips, entries and applications whose windows come and go and answers that come late or
never, and holds every deed against what was on the screen. `search_all_draw_tests.blood` has the sizes. Take one line out of a rule and one
of them fails; a new rule needs a test that does the same.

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
- **What shows changes only with a frame.** Each surface takes its own commit at once, and one that comes between two frames is a
  frame with one part new and the others old. So a node that is drawn again while it shows is committed when it is placed
  (`Stage.finish`, `Stage.place`), and one that is dropped goes with the next frame (`Stage.drop_node`). `Desk.heed` looks at that
  in every test of the shelf.
- With each letter of a search the cards change where they stand and as bright as they are, in one frame: nothing rises, fades or
  grows dark (`App.fill` with `Change.Other`). Only at a place that had no card one fades in, and one that nothing follows fades out.
- Cards that come at the same time begin together, when the last of them is drawn (`App.begin`): they are drawn one by one, and
  would come in like that. When all of them are drawn in the first 40 ms of an opening they are there at once, and so is a
  picture that comes in that time or before its card has begun. A later one fades in.
- What a first visit to a list has to wait for begins before it: the list is asked for when the button goes down (`App.want_list`),
  and the fonts, which take about 45 ms, are loaded from the moment the panel with all sources opens.
- The shelf comes and goes as a whole: nothing on it is faint on the way, and nothing shines through it. A sheet over the
  row (the one about a picture, the full view) goes along; `forget` takes it away, or `show` when the shelf is called back.
- First goes what leaves, then the others move up (`App.move_up`), then comes what is new, when no other card is where it
  stands (`App.is_clear`). Another command on the way sends them on from where they are: no card ever jumps. One that would
  have to pass over others goes out where it is and comes in where it belongs (`part_ways`). Search results are there at once.
- A change of tab or source is one change for the eye, although the daemon's answer comes after the cards that are here already
  (`Talk.turned`, `Change.Rest`). A card at its place stands still. Any other comes in where it belongs, in 75 ms, from nothing
  and from 4 px below: also one that was still going out somewhere else. None goes sideways, and the next change replaces it.
- When a Delete or an Undo follows the last one within 140 ms, nobody waits for the full motion of each (`App.count_edit`): the
  edge that burns stays as it was painted and fades in 24 ms (`cut_veil`), and no other is painted. A card goes in 36 ms, and the
  row follows with a pull of 88 from where it is. A card that comes back takes 36 ms too, as soon as its own place is free, however
  far the row still has to go. After 160 ms without another one the motion of the theme is back.
- The row runs to the chosen card, but not past more than 90 (`LONG_WAY`): it would run faster than cards can be drawn, and stand
  empty on the way. From there the new cards take the places of the old ones with the next frame (`App.leap`).
- The surface of a veil that is turned around stays: taken off and put on again it is missing for one frame.
- Words in the bar come in 100 ms, from 4 px to the left, and go in 80 ms where they stand. Other words change them at once.
- Questions, warnings and what says why something is off never have an effect of a theme.
- At rest there is no clock that runs, and the drawings of the lip and of the veil are given back (`Stage.bare`).

## Settings window

Part of `yobu-shelf`. A change applies at once: the shelf wears it right away and `settings_update` follows 0.4 s
later, with `base_revision`. A change that keeps less history deletes items at the daemon, so it is asked about
first, like network permission, deleting the analysis and restoring the defaults. When another program changed the
file, the window shows its settings, and says so when a change made in the window was lost by that.

The shortcut (`shortcut` in `config.toml`, `pkg/base/keys.blood`) is a line of the page General. While it waits for keys the window has
all of them: on Wayland through `zwp_keyboard_shortcuts_inhibit_manager_v1`, which `screen.cpp` has too and marks the window for, so
that the daemon does not open the shelf when it hears the present ones. `settings_update` takes the keys before it writes the file and
refuses with the reason when it cannot (`pkg/daemon/shortcut.blood`); it and `settings_get` say in `keys` which ones work. Hyprland
forgets what it was told when it reads its files again, so the daemon writes the keys that it took to `~/.local/state/yobu/shortcut`, and
the block of `scripts/integrate-hyprland.py` reads them there, never from `config.toml`: what a hand wrote is checked first. Only names
that `Keys` knows ever get into what Hyprland is told. The bind that goes is Yobu's own (`yobu_bound`), as `hl.unbind` takes every
bind with these keys, whoever made it.

"Open with" (`opens_with`, the name of a source) is a line there too, once more than one source is switched on. The shelf opens at that
one, or at the first source with cards of its own while it is switched off. A new shelf knows only the clipboard until `sources` is
answered: nothing of it is shown before, and what was typed goes along (`App.wanted`). A source named by `yobu show` comes first.

The row of cards ends 20 px from both ends of the panel, wherever it is scrolled to; only the line around the chosen card reaches 6 px
past that. A card that lies in that gap is not to see, so no key or click means it (`App.row_box`, `App.in_sight`).

The list at the side has General, Themes, Plugins, Search all and About. The other pages open from a row of the page Plugins or by the
search, which knows the words of all of them, also the names of settings that went. A page of its own has the way back at
its head, and Escape takes it. `PAGES` counts them (`prefs_pages.blood`), and `prefs_tests.blood` has a table of every
setting there ever was, with its page.

The line that the words mean is in view, also when it stands below "More" or at the end of its page (`meant`,
`App.show_found`): by its name first, then by what stands below that and by a few more words (`Line.said`). A new line that
people may look for by another word gets that word there, not at its page.

**The page About** (`about_page.blood`, `pkg/base/about.blood`) says which Yobu this is, and its rows open pages of the web. The shelf sends
`about` with the name of a row, never an address or a text: the daemon has both (`about_link`, `about_line`), and opens no other ones from
there. The addresses stand in programs that people keep for long, so what is behind them stays: `docs/TROUBLESHOOTING.md`,
`THIRD_PARTY_NOTICES.md` and `.github/ISSUE_TEMPLATE/problem.yml` keep their names. The browser gets a token of the compositor, as an
application does (`Stage.let_before`). In a window that is too low the two captions go (`caption_h`), and the page never has to be scrolled.
Its upper half is about updates (`news.blood`): `news_words` has every sentence and what the button does. The one question whether Yobu may update itself
is as high as the three rows that come in its place, so that nothing moves, and it is asked once. A click counts for what was drawn, not for what has come since.

**The page Plugins** (`plugins_page.blood`) asks `plugins` when the window opens, when it gets the keyboard, with every
event `sources`, and when `~/.config/yobu/plugins` or a folder in it changes. That folder is watched only while a page about
plugins shows. The switches of the clipboard, of image search and of link previews write the settings. Those of plugins ask
`plugin_switch`, one after the other and each with the `turn` of the answer before; they show at once what was chosen. While
the clipboard is off, image search and link previews keep their setting and wait.

**One plugin among many** (`narrow.blood`, `find.blood`). There is one search, the field of the window. On this page its
words leave only the rows that show them, and a group only with a row of its own. `Sought` holds the words as they are
compared: each may stand anywhere in the title, in the line below it or in the last part of the plugin's name, without
capitals and accents; the whole name counts for words with a "." or "/" in them. What a plugin says of itself (`about`) is
not on the row and finds nothing, and so does a version that had no room there. When no row has the words but the page itself
is meant by them, all rows stay.

- Words that begin on this page are about it (`Installed.own`): it stays, and says "Nothing found on this page." when no row has
  them. The list at the side shows which pages have them, and Down goes into the rows, or to the first of those pages when there
  is no row. From another page words lead to the first page that has them, "clipboard" or "emoji" to that page and not to its
  row (`App.best_page`); the arrows go through all of those pages, and after the last one into the rows.
- A list without an icon has the first letter of its name (`Pen.letter`), here as in the bar and the panel. Before it was allowed
  it has the mark of all plugins: its name is nobody's word yet.
- `mark_colors` gives the mark of a hit, here and in the panel with all sources, for the ground that the words stand on.
- `Installed.rows` has all rows, fitted once for a width (`App.fitted`); `App.narrowed` takes from them what the words and
  the choice leave, and counts. Every row is as tall as the tallest of all, so nothing changes its height while somebody
  types. With 60 plugins a letter takes less than 2 ms to its frame.
- From nine rows on (`MANY_ROWS`) there are the buttons All, On, Off and New (`Pick`). New is each row that asks for something:
  new, changed, broken, too new for this Yobu, or switched off by Yobu. A button is there when the page has any row for it; its
  number says how many the words leave. The choice is gone when the window closes or a page is chosen in the list, and is
  kept on the way back from the page of a row, as the words are.
- A row that was switched stays (`Installed.kept`) until the words, the choice or the page change, also when its switch took away
  the words that found it. When the row with the keyboard goes, the nearest one gets it, or the buttons (`App.nearest`).
- `App.put_in_order`: what somebody added stands with what asks for something first, then by title. That is decided when the
  page opens and when a plugin is added, never by a switch.
- What warns stands above all rows, whatever was typed or chosen: that the daemon could not read the folder, that it left some
  out (`why` of its answer), and that plugins with code are off.
- A row that goes gives its surface back with the next frame (`Prefs.gone`), the one that moves the others: a surface that
  is destroyed is gone from the screen at once.
- The folders that are watched are the first 64 by name (`watched`). The daemon reads those of installed plugins before others:
  when there are more than 64, a change in one that is not watched shows when the page opens again.
- `Sought` and `App.draw_counts` (names with numbers, one of them chosen) know nothing of plugins, for another list that
  needs the same.

**The page Search all** (`order_page.blood`) has a row (`Kind.Rank`) for each of `SearchAll.rows`, and changes the settings only with
`put` and `turn`. `App.open_order` opens the window at it. It asks `sources` with the window and is not built before the answer, and
when others come (`App.mind_order`) it is another page. The search finds it by the names on it too, but a name leads there only when no
other page has it.

- A row is held once the pointer has gone 5 px with it (`Order.pull`). What is under the hand is a second drawing above all rows
  (`LIFTED`, made anew for each, because the last surface lies on top); its own place shows it pale and the others stay where they are.
  The settings change when it is dropped, and are saved once, as always. At the ends of the page it rolls.
- Escape, leaving the window, losing the keyboard, other sources and other settings from outside put it back, and nothing is saved. No
  other key means anything while it is held.
- With Alt and the arrows, Home or End a row goes the same way without a hand. It keeps the keyboard, and stops at the ends.
- Each row that has another place now goes there in 0.1 s from wherever it was (`Order.from`), so one move can follow the other. The
  moved one lies above them on its way. `Order.way` has to be at its end when nobody moves: the window draws as long as it is not.
- A source that has to be unlocked has a row, with its switch off. With one source there is nothing to hold and no Alt+A, and the page
  says where another one comes from.
- `order_page_tests.blood` does all this with a made-up daemon, also in any order; `scripts/e2e/everything.py` has the file.

**Allow** (`allow_page.blood`) is the page of a plugin with two buttons more. What the plugin says of itself stands in a
box, in the typeface of code, sign by sign (`Type.exact`: no arrow for `->`), with a sign for each character that cannot be
seen; all other words are Yobu's. When it is to replace a plugin, the name, author and version that this one has stand below
the new ones, after "Until now", and what the daemon `warns` of comes first. The page has only colours of `telling(.Allow)`.
"Allow" counts for exactly what was on the screen:

- every line stood in the window whole, in a frame that the compositor has shown. Of a long list the first and the last
  part have to; what is between them can be read, and "Go on" leads past it;
- 0.7 s have passed since then, and the button itself was shown as one that can be pressed before the press;
- it was a click, or the Enter key after Tab had shown its line around the button. The space bar, a held key and a key that
  comes too early do nothing;
- the shelf, which lies above every window, is closed. It closes when the page comes, and any program can open it again:
  what is drawn then is not seen, and the page says so. After that, after a question, and when the window gets the keyboard
  or the pointer back, the 0.7 s begin anew, for the second half of a double click on whatever lay over the button;
- since that nothing changed: a new look (the folder changed, the daemon refused, the page was left) starts all of it anew.
  While its answer is on the way nothing can be allowed. The same files again are as good as seen, and are allowed with the
  number of the new look: a program that writes into the folder all the time cannot keep the button from coming.

A button that leads back leaves its place to a row with a switch. For half a second (`Installed.calm`) a press within 6 px of the
last one is the second half of that click and does nothing, and neither does the Enter key, unless an arrow key or Tab has led to
another place since. A key that is held down counts once, on every page of the settings. The time is only compared when a press comes, so nothing wakes the window for it.

A line gets its surface when it first comes into view, and a part of a list gives it back when it is far away.

The page Themes shows what `Themes.load` finds, and reads the folder again when a file in it changes. Pasting a theme and
deleting one go through the daemon; a deleted one keeps its tile and its file for five seconds, for Undo, or until the
page is left. It stays when it was chosen, added or changed again in that time: `theme_add` answers `same` and touches
the file, and the shelf compares the file's time.

The card of a copied theme sends `theme_add` with the item's id; `taken` makes the card ask. Once the theme is with the
others the settings follow: through the window when it is open, else with `settings_get` and `settings_update`, and the
shelf wears them when the daemon has saved them.

The shelf and the window change their colours in one frame: `App.dress` marks everything, and nothing is shown before
all of it is drawn anew.
