# Yobu

Yobu is a fast, secure clipboard shelf for Hyprland. It is written in [Blood](https://github.com/anomalyco/blood),
a pre-alpha language, and builds with exactly version 0.0.26 of its compiler. Expect rough edges there, not in how
your clipboard is stored: that is SQLCipher.

![The shelf at the bottom edge](assets/shelf.webp)

| Search, also in the text of images | At the right edge | Settings |
|---|---|---|
| ![Searching for a word](assets/search.webp) | ![The shelf at the right edge](assets/right.webp) | ![The settings window](assets/settings.webp) |

These are screenshots of the program itself in Hyprland, with made-up clips.

## What it does

- Keeps text, links, images, code, colours, emoji, files, rich text, e-mail addresses and phone numbers in an
  encrypted history, and shows them as cards on a shelf at any edge of the screen,
  in a small list next to the mouse cursor, or as a launcher in the middle of the screen: one field that searches
  clips, applications and emoji together, with a preview of the chosen result.
- Searches everything but covered clips, including text and objects found inside images. `ocr:query` and
  `object:query` search only those.
- Copies, pastes straight into the window you came from, opens links, and keeps favourites for good.
- Recognises code languages, reads text in images and finds objects offline, with models inside the program.
- Shows which application a copy came from, never a window or document title. A screenshot that comes through swappy
  or satty is called one and carries the application below that tool.
- Skips password managers, and whatever a program marks as not to be stored, as KeePassXC, 1Password and Bitwarden do
  with passwords, and Firefox and Chromium with those and with every copy from a private window.
- Hides what looks like a secret and what you hide yourself: covered on the shelf, and not found by a search.
- Turns anything too large into a placeholder that expires after 24 hours.
- Has every emoji beside the clipboard, found by name in English and Turkish (the cards show the English one), and takes
  [lists of your own](docs/LISTS.md): signs, snippets, whatever you paste often. Yobu asks before it uses one, and nothing
  in a list runs.
- Searches all of them at once in a place of its own, "Search all": the clipboard, the emoji, your lists and applications take turns,
  in the order you choose in the settings.
- Lets you switch each part off: the clipboard, the emoji, reading pictures, looking links up.
- Without a key from the Secret Service it keeps history in memory only and says so. It never writes a plain database.

## Five small programs

| Program | Runs | Job |
|---|---|---|
| `yobu` | always, and as the command line tool | capture, encrypted history, search, tray |
| `yobu-shelf` | from opening until a minute after closing | draws the shelf and the settings window |
| `yobu-lens` | while there is an image or code to look at | decodes images, runs the models |
| `yobu-link` | for one link, or while the shelf shows your threads, and only if you allow it | fetches a link's title and picture, or asks T3 Code on this computer |
| `yobu-plug` | for one plugin | runs its code on what it is given, without files, network or anything else |

See [Architecture](docs/ARCHITECTURE.md), [Security](docs/SECURITY.md) and the [plugin SDK](docs/PLUGIN-SDK.md).

## Compared with the first version

Yobu began as a Rust daemon with a Quickshell interface. Medians of both versions in the same test setup (Ryzen
desktop, nested Hyprland at 5120x2160 and 165 Hz, made-up history of 1000 clips unless noted):

| | Rust and Quickshell | Blood |
|---|---|---|
| Opening, first movement | 61 ms | about 5 ms |
| Opening, finished | 432 ms | 139 ms |
| Closing, finished | 191 ms | 101 ms |
| Search, results in place | 241 ms | 82 ms |
| Memory while waiting | 183 MB | 8.5 MB |
| Memory with the shelf open | 310 MB | 25 MB |
| Memory after use, closed for a minute | 352 MB | 8.6 MB |
| Newest 100 of 4,258 clips (206 MB) | 432 ms | 0.8 ms |
| One letter searched in them | 380 ms | 7.6 ms |
| A new copy added to them and listed | 1,400 ms | 3.3 ms |
| Reading the text in a 4K screenshot, 3,200 characters | 7.2 s | 3.5 s |
| Wrong characters in that text (36 pictures) | 20.9 % | 0.6 % |
| 5 MB picture back to the clipboard | 22 ms | 16 ms |

When the shelf program is not running yet, which is the case a minute after the last use, the first movement takes
about 28 ms. Reading takes longer the more text there is: about 15 s for a 4K screen full of small letters, which has five
times as much.

## Install

Arch Linux packages, for building and for running:

```text
base-devel git clang lld cmake ninja curl python openssl cairo pango libxkbcommon xdg-utils
```

and a Secret Service such as `gnome-keyring`. Then:

```bash
./install.sh
```

If Blood 0.0.26 is missing, the installer says how to get it. The first build also downloads and builds
[ncnn](https://github.com/Tencent/ncnn), pinned by checksum. [Installation](docs/INSTALL.md) lists every file it
touches, how it replaces the older Rust version, and how to remove it.

On Windows 10 and 11 one file installs it: [Yobu on Windows](docs/WINDOWS.md). On a Mac with Apple's chip it is an application like any
other: [Yobu on a Mac](docs/MAC.md).

Useful commands:

```bash
yobu show
yobu query --query 'invoice'
yobu pause --minutes 10
yobu status
yobu doctor
yobu smooth    # counts how smooth the shelf is while you use it
yobu settings
yobu theme list
yobu vision status
```

## Keys

`Super+Shift+V` opens the shelf, and the settings take other keys for it (General, Shortcut). It is Hyprland's global
shortcut `yobu:toggle`, and `yobu toggle` does the same from a script or in another desktop. Arrows move across cards, typing searches, Enter or a click pastes, Tab
switches between cards and search, Ctrl+Tab cycles types, Ctrl+S toggles favourite, Ctrl+H hides the chosen clip and shows a hidden one
(Ctrl+Shift+H then shows it for good),
Ctrl+C copies the chosen card, Alt switches favourites and all, Delete removes the item (while a search is typed, only
with the cursor at its end) and Ctrl+Z brings it back within five seconds, Ctrl+1 to 9 pastes one of the first nine
cards, Ctrl+Enter or Ctrl+click opens a link, or uses a theme. The icons before the search are what can fill the
shelf: the clipboard, the emoji, lists. Alt+1 to 9 goes to one of them and takes along what you typed, and `:` as the
first letter goes to the emoji. Alt+A goes to Search all, and each card there does what it does in its own place: a clip is
pasted, an application starts. Alt+0 shows all of them, with a field to find one by its name; when there are more
than six, a click on "…" behind the icons does too. An entry of a list that does not fit on its card opens with Enter,
and is pasted by one more once you have seen its end. Where the card of an entry that somebody else wrote is not wholly
in view, Ctrl and its number first bring it there, and the next press pastes it. What counts is the card you saw when the
key went down, also when a new clip has just moved the row. If another program takes the clipboard before the paste,
nothing is pasted and the shelf comes back for a few seconds to say so, while what you type still goes to your window.

## Themes

![One shelf, cut into the dark sides of the seven themes](assets/theme-bands.webp)

Seven come with Yobu, each for light and dark, and there are the wallpaper's colours where Caelestia makes them. Choose
one on the page Themes of the settings, or let the shelf follow the desktop. Each of the seven also moves in a way of its
own, Ocean like a tide and Ember like a glow; **Quiet** on that page gives all of them the plain motion of Yobu. To use
another theme, made for Yobu, T3 Code or VS Code, copy it anywhere: its card has a button for that.

Your own needs two colours, and Yobu works out the rest so that everything can be read:

```json
{ "yobu": 1, "name": "Midnight Lemon", "dark": { "canvas": "#15151f", "accent": "#ffd24a" } }
```

[The guide](docs/THEMES.md) shows how to make one, step by step, and [the specification](docs/THEME-SPEC.md) has every
rule.

## Configuration

`~/.config/yobu/config.toml`, or the gear button. History keeps 1000 items for 30 days within 256 MiB; favourites
do not count. [`config.default.toml`](config.default.toml) shows every setting.

The page Search all of the settings has a row for the clipboard and for each plugin that brings cards of its own: drag them into your
order, or use Alt and the arrows, and switch off what should not be found there. It stays in its own place all the same.

Link previews are off until you allow network access:

```toml
[providers.url_preview]
network = true
```

They use HTTPS only, refuse private addresses and keep what they fetch until the daemon restarts. The daemon itself
cannot open a network connection. A site that turns programs away shows as its name and address.

X gives a post's words, not its picture. Yobu can ask [FxTwitter](https://github.com/FxEmbed/FxEmbed) for it, a free
service that is not part of X. It learns which post it is and your internet address, so this has a switch of its own:

```toml
[providers.x_pictures]
network = true
```

The plugin **T3 Code threads** shows what your agents work on: which ones wait for you, which ones work, and what they ask. Allow it in the
settings and sign in once: on the page that T3 Code opens, paste a code from its settings (Sharing & access), and after that choose
"Read only", because it goes to "Auto" when a code is typed. Yobu then talks to T3 Code on this computer, nowhere else, and
only while the shelf is open. Enter opens the chosen thread in T3 Code.

You can also answer an agent's question on its card. That is off until you sign in a second time, under "Answer agents from Yobu". T3 Code has
no sign-in for answers alone: this one could also start, message and stop agents, and with "Full access" change T3 Code's settings. Yobu only
sends the answer you gave. T3 Code lets it answer agents that can do no more than the sign-in, so those with full access need "Full access".

## Development

```bash
export BLOOD_QUERY_V2_COLD=1 BLOOD_TOOLCHAIN_AUTO=0
scripts/build-plugins.sh      # which plugins come with Yobu; nothing compiles without that list
blood check
blood lint pkg
blood lint kit
scripts/build.sh              # the five programs, in build/
scripts/build-test-plugins.sh # the plugins that the tests start
blood test --timeout=20       # needs a font with emoji in colour
scripts/e2e.sh                # runs the built programs together in a sandbox
```

[The build contract](docs/BUILD-CONTRACT.md) has the packages, the socket protocol and the rules for the code.

Yobu is licensed under GPL-3.0-or-later; [third-party notices](THIRD_PARTY_NOTICES.md) list what it includes.
