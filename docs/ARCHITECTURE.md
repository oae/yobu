# Architecture

Yobu is a launcher that remembers what was copied. It searches clips, applications, emoji, lists and the threads of agents, and pastes,
starts or answers what is chosen. It is five programs with one job each. [The build contract](BUILD-CONTRACT.md) has the exact socket protocol, store
interface and code rules.

1. `yobu daemon` owns the encrypted store, search, clipboard capture, retention, the tray item and the private control
   socket. It never decodes an image, runs a model, draws, or opens a network connection.
2. `yobu-shelf` draws the shelf and the settings window. The daemon has systemd start it when it is needed, with a
   channel of its own to ask and be told over; it stays for a minute after closing so the next open is instant, then exits.
   Without the daemon it leaves too. It never opens the database.
3. `yobu-lens` decodes images and runs the models. As a worker it takes jobs from the daemon until there are none; as
   a preview helper it answers the shelf. Its memory goes back to the system when it exits.
4. `yobu-link` fetches the title and picture of one link, if the user allowed network access, and exits. For the threads of T3 Code
   the daemon has systemd start it with one end of a channel. Then it asks T3 Code on this computer every two seconds, until
   the daemon hangs up because the shelf was closed. An answer to an agent's question is sent by one of its own, which then ends.
   Another one asks GitHub for a newer Yobu, when the user wants that; the daemon checks what it brings.
5. `yobu-plug` runs one plugin: machine code made from Blood. It takes a copy of the file that nobody can change, looks
   whether that is the one that was allowed, gives up everything but reading its input, writing its answer and ending,
   and only then runs its first instruction. It has no files, no network and no environment. For an action it is a new
   process each time, which gets the text through a pipe and answers through another; for the looks of cards it is one
   that stays while the shelf is open, and the cards go through shared memory. It does not outlive whoever started it.
   No clip gets there yet. The daemon starts it to have applications or threads put in order, the daemon and `yobu plugin build` to have a
   `plugin.json` read, and `yobu doctor` to see whether the wall can be raised.

## Provider contract

Items are one common envelope: identity, provider, kind, title, subtitle, icon, preview, metadata and declared
actions. `provider` is `clipboard`, or the name of the plugin that an entry comes from. The envelope stays provider-neutral.

## Sources and plugins

A **source** fills the row of cards. The clipboard is one of them and built in; every other is a plugin, as a list or by putting
the applications of this computer or the threads of T3 Code in order. Sources of all kinds use the same tabs, cards, keys and search
field. The shelf searches a list itself; the daemon hands it over once and counts what was used. Entries of a list never enter
the history.

**Text tools** are no source: they stand in the menu of a clip, those that can do something with it. The daemon looks through the text for secrets, runs the tool, looks through
the answer, and keeps both until the person pastes, copies or leaves it. The shelf compares them and shows what is another. Only what
was pasted or copied becomes a clip, and it is marked for good.

**Applications** are read, counted and started by the daemon; the plugin only says in which order they stand and under which headings.
The daemon asks the person's systemd for a service for each start, so nothing that was started belongs to Yobu.

**Threads** are those that agents work in, in an app of this computer that the person signed Yobu in to; today that is T3 Code. Yobu knows how
to ask it, and the plugin again only says in which order they stand. They are in memory while the daemon runs, never in the history file.
The question of an agent is answered on its own card (`pkg/shelf/answer.blood`), with a sign-in apart from the one that reads.

What comes with Yobu is a plugin like any other, with the same `plugin.json` and the same wall. Its digest is built into `yobu`, so a
list needs no yes; one with code does. Everything else lies in `~/.config/yobu/plugins` and is off until somebody has looked
at it in Settings and allowed those very files. The daemon keeps a row for each in the encrypted history file, and the list with
it; copies of images lie in `~/.local/share/yobu/plugins`, in a folder that is called after the plugin's digest.

What a plugin can do is a short list, `pkg/daemon/abilities.blood`. Each has its files, its sentences for the person and its way to be
ended, and a new one touches no other.

## Clipboard pipeline

The daemon speaks Wayland's data-control protocol itself and reads the best type of each selection, in the order URI
list, picture (PNG, else JPEG, else WebP), text, as a bounded stream. It reads nothing of a selection that a password
manager marked. Data is never accepted merely because its offered
MIME type says it is safe.

The built-in classifier covers image, link, text, code, color, emoji and file items, along with rich text, email,
phone, data-URL and oversize records. Exact structured matches take precedence. Remaining non-sensitive plain text is
sampled at 1 KiB from each edge for Magika in `yobu-lens`, which may promote ambiguous text to code. Copying the same
content again refreshes the existing item. Opening an existing database never reclassifies history. Only when Yobu has
learned to recognise more secrets does it go through the text it already has, once, half a millisecond at a time.

Whether a text holds a secret is judged from all of it. The first 16 KiB are judged before it is stored. A longer one stays
covered while the rest is judged in steps, some 25 ms for 2 MiB, and an open shelf hears of it when that is done.

Capture limits are 2 MiB for text and HTML, 25 MiB for compressed images, 1 MiB for URI lists, and never more than
32 MiB. Data of any other type is not read. Exceeding a limit creates a metadata-only entry without a paste action; it
expires after 24 hours.

A change to the history sends one content-free `changed` event to an open shelf, which queries again. Clipboard
contents never cross that channel.

## Storage and search

SQLCipher encrypts the entire database. Its 256-bit random key is stored through Secret Service, not in config or
environment variables. FTS5 indexes bounded previews and derived image text. Search never decodes images or scans full
payloads. Copy and paste always read the original payload; prettified code is for the card only.

Collections and tags are join tables, kept from earlier versions; nothing creates them today. Favorites and collection
membership exempt an item from time, count and budget retention.

## Themes

A theme names two colours, the ground and the accent; `yobu.base` works all others out in OKLCH, so that every program
shows the same ones. Themes are data from anywhere, also from the clipboard: bounded JSON, never code or paths.
The daemon recognises one when it is copied, writes and deletes the files of the user's own, and has the desktop's
settings portal asked whether it wants light or dark; it is told when that changes and never looks for it.
[The guide](THEMES.md) shows how to make one, [the specification](THEME-SPEC.md) has the format and all numbers, and
[the schema](theme.schema.json) is for editors.

## Local image understanding

`yobu-lens` contains PP-OCRv5 Mobile detection and recognition and YOLOX-Nano, run by ncnn. Jobs run one at a time, at
low priority, and wait while the shelf is open, except for a picture copied meanwhile or just before. Direct clipboard
images and, when enabled, a single verified local image file are eligible. Directories are never listed and links never
followed.

OCR text and object labels are stored in the encrypted database and indexed. `ocr:` and `object:` restrict a search to
one of them. Text that looks like a secret deletes the result and marks the item sensitive. If an item is copied again
while its job runs, the old result is dropped. Enabling analysis affects new captures only; indexing the history is an
explicit, cancelable settings action. There is no download path.

## Performance budget

- Shelf visible in under 100 ms p95.
- Search response under 25 ms p95 for 10,000 indexed records.
- No payload decode, OCR, desktop-file scan or payload-scanning migration on open.
- Previews are made only for visible cards, by a separate process, at the size they are painted, and live in the
  private runtime folder until the daemon starts again.
- The shelf keeps which installed fonts its styles are drawn with, and nothing else, in `~/.cache/yobu/fonts`. A change
  to the desktop's fonts, font settings or language makes the next start ask the font library again. For other scripts
  and emoji a second thread loads every installed font, a moment before the first card with such text comes into view;
  a card or search text that is there sooner waits for them, and nothing else does.
- The shelf's surface is bounded to the visible shelf; at the right and lower edge it also reaches past the screen, as
  far as it is thick, so that sliding cuts nothing. Closed, it is a masked 1x1 surface or gone; no full-monitor dimmer
  is ever drawn.
