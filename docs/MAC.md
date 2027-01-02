# Yobu on a Mac

Yobu finds what you copied, starts applications and picks emoji, from one shortcut: [what it can do](../README.md). For macOS 14 and later, on Macs with Apple's chip (M1 and later). [`Yobu.dmg`](https://github.com/oae/yobu/releases/download/v0.3.0/Yobu.dmg)
is all you need.

## Installing

Open `Yobu.dmg`, drag Yobu to *Applications* and start it from there. The shelf opens, and Yobu's sign appears in the menu bar. From then on
Yobu starts with your Mac.

Yobu is not signed with a certificate of Apple's yet, so macOS stops the first start: *System Settings, Privacy & Security*, then *Open
Anyway* beside Yobu. If you would rather be sure, build it yourself (below).

`⌘⇧V` opens and closes the shelf. Other keys can be chosen in its settings under General, Shortcut. In the shelf `⌘` does what `Ctrl` does on
Linux, see [Keys](../README.md#keys).

To paste for you, Yobu has to press `⌘V` in the program that you came from. macOS wants to be asked for that: the first time that you paste it
shows where to turn it on, *System Settings, Privacy & Security, Accessibility*. Without it Yobu copies, and you press `⌘V` yourself.

The settings say under *About* when there is a newer Yobu, and *Download* fetches it with your browser ([how](../README.md#updates)). It cannot
install itself yet. Quit the old one from its sign in the menu bar (right click), drag the new one over it and open it. History and settings
stay. While Yobu has no certificate, macOS takes each new one for another program: it asks once more whether Yobu may use its key,
and for Accessibility.

What it puts on your Mac, all of it for you alone:

| Where | What |
|---|---|
| `Yobu.app` | the programs, their licenses, and the plugins that come with Yobu |
| `~/Library/Application Support/Yobu` | `config.toml`, your lists, themes and plugins, the encrypted history in `data`, and what is needed only while Yobu runs in `run` |
| `~/Library/Caches/Yobu` | previews, for as long as Yobu runs |
| `~/Library/LaunchAgents/io.github.oae.yobu.plist` | that Yobu starts with your Mac |
| your login keychain | the key of the history, as `Yobu history` |

## Removing it

`/Applications/Yobu.app/Contents/MacOS/yobu-shelf uninstall` in Terminal ends Yobu, takes away that it starts with your Mac, and asks whether
what you copied and your settings go as well. `Yobu.app` goes to the bin.

## What is different there

- The shelf keeps clear of the menu bar and of the Dock.
- macOS tells no program when something is copied, so Yobu looks twice a second whether there is something new. That takes next to nothing.
- What a password manager marks as secret or as not to be kept is not read, as everywhere.
- `Yobu.app/Contents/MacOS/yobu` is the same command line tool, `yobu doctor` for example.

## Building it

`scripts/build-mac.sh` makes `build/mac/Yobu.dmg` on a Mac with Apple's chip. It needs Blood, Xcode's command line
tools, cmake and ninja. An image for a plugin is only made on Linux, so two things have to be there already; the script says which.
`.github/workflows/ci.yml` does all of it for every change: it builds on a Mac, runs the tests there, starts the result and keeps `Yobu.dmg`
with the run for a week.
