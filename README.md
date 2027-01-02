<p align="center"><img src="assets/yobu.svg" width="88" alt=""></p>
<h1 align="center">Yobu</h1>
<p align="center"><b>One shortcut for what you copied, what you want to start, and what your agents ask.</b><br>
Linux · Windows · Mac</p>

![Typing "mail" finds a copied text, an emoji and an application, and Enter starts it. Typing "sunset" finds a picture by the words in it.](docs/media/launcher.webp)

Press the shortcut and type. Yobu searches everything you copied, your applications, every emoji and your own lists at once, shows what it
found, and Enter does the right thing: a text is pasted into the window you came from, an application starts, an emoji lands where you
were writing. It opens in about 5 milliseconds and takes 8.5 MB while it waits.

What you copy is encrypted and stays on your computer. Yobu goes online for nothing unless you switch it on.

All films here are the program itself, with made-up clips and applications.

- [Find what you copied](#find-what-you-copied)
- [Change a text before you paste it](#change-a-text-before-you-paste-it)
- [Start applications](#start-applications)
- [Write with emoji](#write-with-emoji-and-your-own-lists)
- [Keep secrets covered](#keep-secrets-covered)
- [Answer your agents](#answer-your-agents)
- [Make it yours](#make-it-yours)
- [How fast it is](#how-fast-it-is)
- [Install](#install) and [Keys](#keys)

## Find what you copied

![The shelf at the bottom edge: typing "sunset" finds a screenshot of a timetable by its text, and Enter pastes it into a note.](docs/media/shelf.webp)

Text, links, pictures, code, colours, files, rich text, e-mail addresses and phone numbers, each on a card that shows what it is.

- **Search reads your pictures.** The text and the things in them are recognised on your computer, by models inside the program.
  `ocr:query` and `object:query` search only those.
- **Code looks like code**: its language is recognised, and it is coloured.
- **Paste goes straight back** to the window you came from, `Ctrl+1` to `9` for the first nine. Favourites stay for good,
  in the order that you give them: hold one and drag it, or use `Alt` and the arrows.
- **You see where it came from**: the application, never the title of a window or document. A screenshot that comes through swappy or
  satty is called one, and carries the application below that tool.
- **Links can show their title and picture**, if you allow it.
- Something too large leaves a placeholder that goes after 24 hours.

## Change a text before you paste it

![Ctrl+K on a copied link offers "Remove tracking". The result says what was removed, and Enter pastes the short link into a note.](docs/media/change.webp)

`Ctrl+K` on a clip shows what can be done with it: a link without the parts that only track you, JSON laid out or on one line, SQL with
a line for each part, a text in capitals or small letters, lines sorted, joined or without the empty ones, `%20` and Base64 as the words they stand for. You see the result, with every
change marked, before you paste or copy it. What you copied stays as it was.

These are the **Text tools**, a plugin that you switch on in the settings. A tool runs only when you choose it, gets that one text, and can reach neither
your files nor the network. A covered clip is never given to one.

## Start applications

![Typing "atlas" finds the application Little Atlas, Ctrl+K shows what else it offers, and Enter opens "Plan a journey".](docs/media/apps.webp)

The ones you use most stand first. Say once in the settings, under Plugins, that Yobu may show them. `Ctrl+K` shows what else an application offers, a new window or a new message for example, and starts
it right there. On Linux you also see which ones were changed by you or lie only in your own folder, so nothing slips in unseen.

## Write with emoji and your own lists

![The small shelf beside the mouse: one Enter pastes a text, then ":" and "sun" find an emoji.](docs/media/cursor.webp)

`:` as the first letter goes to the emoji, all of them, found by name in English and Turkish.
Signs, snippets, whatever you paste often comes as a [list of your own](docs/LISTS.md): a plain file with one entry a line. Yobu shows
it to you before it is used, and nothing in it runs.

## Keep secrets covered

![Ctrl+H hides a clip, and shows it again. A password was covered by itself.](docs/media/hide.webp)

- What a password manager marks is **never stored**, as the apps of KeePassXC, 1Password and Bitwarden do. The same goes for every
  copy from a private window of Firefox or Chromium.
- What looks like a password, a key or a card number is **covered by itself**. A search does not find it.
- `Ctrl+H` **hides anything else** you would rather not have on the screen.
- The history is **encrypted**, with SQLCipher and a key that your system keeps. Without that key it stays in memory only, and Yobu says so:
  it never writes a plain file.

[Security](docs/SECURITY.md) has all of it, also what Yobu cannot do.

## Answer your agents

![Threads of T3 Code that wait for an answer. One is opened, an option chosen and sent.](docs/media/answer.webp)

If you work with coding agents in [T3 Code](https://github.com/pingdotgg/t3code), their threads are here too: which ones wait for you, which
ones work, and what they ask. Answer on the card and get back to what you were doing. It is off until you sign in, talks to T3 Code on this
computer only, and [can do no more than you allow](#threads-of-t3-code).

## Make it yours

**Three shapes**: a shelf at any edge of the screen, a small list beside the mouse, or a launcher in the middle. Drag its edge to make it
larger or smaller, pull the small list to where it is not in the way, and choose what it opens with, which shortcut opens it, and on which
screen.

| At the right edge | Settings | Every part can be switched off |
|---|---|---|
| ![The shelf at the right edge](docs/media/right.webp) | ![The page General of the settings](docs/media/settings.webp) | ![The page Plugins of the settings](docs/media/plugins.webp) |

**Seven themes that also move in their own way**, Ocean like a tide and Ember like a glow:

![The shelf opens and closes in each of the seven themes](docs/media/themes.webp)

Each has a light and a dark side, and the shelf can follow the desktop, or the wallpaper's colours where Caelestia makes them. **Quiet** in the
settings gives all of them the plain motion of Yobu. To use another theme, made for Yobu, T3 Code or VS Code, copy it anywhere: its card has a
button for that.

Your own needs two colours, and Yobu works out the rest so that everything can be read:

```json
{ "yobu": 1, "name": "Midnight Lemon", "dark": { "canvas": "#15151f", "accent": "#ffd24a" } }
```

[The guide](docs/THEMES.md) shows how to make one, step by step, and [the specification](docs/THEME-SPEC.md) has every
rule.

## How fast it is

Yobu began as a clipboard shelf in Rust, with a Quickshell interface. Today it does more, in less. Medians of both versions in the same test setup
(Ryzen desktop, nested Hyprland at 5120x2160 and 165 Hz, made-up history of 1000 clips unless noted):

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

`yobu smooth` counts how smooth it is on your computer while you use it, and says where the time went.

## Install

| | Download | |
|---|---|---|
| **Windows 10 and 11** | [**Yobu-Setup.exe**](https://github.com/oae/yobu/releases/download/v0.3.0/Yobu-Setup.exe) | Start it, and the shelf opens. No administrator rights. [Yobu on Windows](docs/WINDOWS.md) |
| **Mac** with Apple's chip, macOS 14 or later | [**Yobu.dmg**](https://github.com/oae/yobu/releases/download/v0.3.0/Yobu.dmg) | Drag it to *Applications* and open it. [Yobu on a Mac](docs/MAC.md) |
| **Linux** with Hyprland | [**x86-64**](https://github.com/oae/yobu/releases/download/v0.3.0/yobu-linux-x86_64.tar.gz) · [**ARM64**](https://github.com/oae/yobu/releases/download/v0.3.0/yobu-linux-aarch64.tar.gz) | One line in a terminal, see below. |

The programs are not signed yet, so Windows and macOS stop the first start. The two guides say in one line how to go on. What is new in each
version, and a checksum beside each file, is with the [releases](https://github.com/oae/yobu/releases).

On Linux:

```bash
curl -fsSL https://raw.githubusercontent.com/oae/yobu/main/get.sh | sh
```

It downloads the newest release, compares its checksum and runs the `install.sh` in it, for your user only and without `sudo`. The same line
again brings a newer version, and `| sh -s -- remove` takes Yobu away. You can [read it](get.sh) first, or unpack the archive and run
`install.sh` yourself.

That takes glibc 2.39 or newer, `curl python cairo pango libxkbcommon xdg-utils` (their names on Arch) and a Secret Service such as
`gnome-keyring`, which keeps the key of your history. At the end it says how Hyprland gets to know the shortcut.
[Installation](docs/INSTALL.md) lists every file it touches, and how to remove it.

### Updates

From version 0.3.0 on Yobu can keep itself up to date. The settings have a page *About* for it, with two ways:

- **Update automatically**, off until you switch it on: once a day Yobu asks GitHub for a newer version, and installs it while nobody uses the shelf.
- **Check now**, and then **Update**: only when you want it.

Your clips and settings stay. Every version is signed, and one without the right signature is not installed. When a new one does not start, the one
before it comes back. Yobu sends nothing about you or your clips; GitHub sees your internet address, as with any download.

*Stable* gives you finished versions. *Nightly* is what was built last night from what is being worked on, when all tests passed: newer, and
with more faults.

On a Mac, and where Yobu came as a package, it only says that there is a newer version.

### Build it yourself

Yobu is written in [Blood](https://github.com/anomalyco/blood), a pre-alpha language, and builds with exactly version 0.0.26 of its compiler.
Expect rough edges there, not in how your history is stored. On Linux add `base-devel git clang lld cmake ninja openssl` and run the same script
in a checkout:

```bash
./install.sh
```

If Blood 0.0.26 is missing, it says how to get it. The first build also downloads and builds [ncnn](https://github.com/Tencent/ncnn),
pinned by checksum. The guides for Windows and the Mac say how it goes there.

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

| | Opens and closes Yobu |
|---|---|
| Linux | `Super+Shift+V` |
| Windows | `Win+Alt+V` |
| Mac | `⌘⇧V` |

Choose others in the settings under General, Shortcut. On Linux it is Hyprland's global shortcut `yobu:toggle`, and `yobu toggle` does the same
from a script or in another desktop. On a Mac `⌘` does what `Ctrl` does here:

| Keys | |
|---|---|
| Letters | search |
| Arrows, `Tab` | go through the cards; between cards and search |
| `Enter`, or a click | paste, start or open what is chosen |
| `Ctrl+1` to `9` | paste one of the first nine |
| `Ctrl+Enter`, or `Ctrl` and a click | open a link, use a theme |
| `Ctrl+C` | copy without pasting |
| `Ctrl+K` | what else can be done with a clip, and what else an application offers |
| `Ctrl+S` | favourite, or not any more |
| `Alt` and an arrow | move a favourite to another place |
| `Ctrl+H` | hide a clip, or show a hidden one; `Ctrl+Shift+H` then shows it for good |
| `Delete`, `Ctrl+Z` | remove a clip, and bring it back within five seconds |
| `Ctrl+Tab`, `Alt` | the next kind of clip; favourites or all |
| `Alt+A` | Search all: everything at once |
| `Alt+1` to `9`, `Alt+0` | go to the clipboard, the emoji, the applications or a list, and take along what you typed; show all of them |
| `:` as the first letter | the emoji |

While a search is typed, `Delete` removes a clip only with the cursor at the end of it. An entry of a list that does not fit on its card opens
with `Enter`, and is pasted by one more once you have seen its end. Where the card of an entry that somebody else wrote is not wholly in view,
`Ctrl` and its number first bring it there, and the next press pastes it. What counts is the card you saw when the key went down, also when a new
clip has just moved the row. If another program takes the clipboard before the paste, nothing is pasted and the shelf comes back for a few
seconds to say so, while what you type still goes to your window.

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

### Threads of T3 Code

The plugin **T3 Code threads** shows what your agents work on: which ones wait for you, which ones work, and what they ask. Allow it in the
settings and sign in once: on the page that T3 Code opens, paste a code from its settings (Sharing & access), and after that choose
"Read only", because it goes to "Auto" when a code is typed. Yobu then talks to T3 Code on this computer, nowhere else, and
only while the shelf is open. Enter opens the chosen thread in T3 Code.

You can also answer an agent's question on its card. That is off until you sign in a second time, under "Answer agents from Yobu". T3 Code has
no sign-in for answers alone: this one could also start, message and stop agents, and with "Full access" change T3 Code's settings. Yobu only
sends the answer you gave. T3 Code lets it answer agents that can do no more than the sign-in, so those with full access need "Full access".

## Five small programs

| Program | Runs | Job |
|---|---|---|
| `yobu` | always, and as the command line tool | capture, encrypted history, search, tray |
| `yobu-shelf` | from opening until a minute after closing | draws the shelf and the settings window |
| `yobu-lens` | while there is an image or code to look at | decodes images, runs the models |
| `yobu-link` | for one link, while the shelf shows your threads, or for an update, and only if you allow it | fetches a link's title and picture or a newer Yobu, or asks T3 Code on this computer |
| `yobu-plug` | for one plugin | runs its code on what it is given, without files, network or anything else |

Something does not work? See [Troubleshooting](docs/TROUBLESHOOTING.md). There are also [Architecture](docs/ARCHITECTURE.md), [Security](docs/SECURITY.md) and the [plugin SDK](docs/PLUGIN-SDK.md).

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
