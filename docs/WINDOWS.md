# Yobu on Windows

Yobu finds what you copied, starts applications and picks emoji, from one shortcut: [what it can do](../README.md). For Windows 10 and 11 on a PC with a 64-bit Intel or AMD processor of the last ten years (AVX2). [`Yobu-Setup.exe`](https://github.com/oae/yobu/releases/download/v0.2.0/Yobu-Setup.exe) is all
you need. It wants no administrator and no other program.

## Installing

Start `Yobu-Setup.exe`. It asks nothing: when it is done the shelf opens. Windows may first say that it does not know the
program, because it is not signed: *More info*, then *Run anyway*. If you would rather be sure, build it yourself (below).

`Win+Alt+V` opens and closes the shelf. Other keys can be chosen in its settings under General, Shortcut; `Win+V` stays with
Windows' own history. The rest is as on Linux, see [Keys](../README.md#keys).

Yobu brings its newer versions itself: in the settings under *About*, when you press *Update*, or by itself when you have switched on
*Update automatically* ([how](../README.md#updates)). You can also start a newer `Yobu-Setup.exe` over the old one. History and settings stay.

What it puts on the computer, all of it for you alone:

| Where | What |
|---|---|
| `%LOCALAPPDATA%\Programs\Yobu` | the programs, their licenses, and the plugins that come with Yobu |
| `%LOCALAPPDATA%\Yobu` | the encrypted history, and what is needed only while Yobu runs |
| `%APPDATA%\Yobu` | `config.toml`, your lists, themes and plugins |
| Windows' Credential Manager | the key of the history, as `Yobu history` |
| Start menu, *Startup apps* and the list of installed apps | an entry each |

## Removing it

*Settings, Apps, Installed apps*, then *Uninstall* beside Yobu. It asks whether what you copied and your settings go as well.

## What is different there

- The keys for Yobu come from Windows itself. When you choose some that another program has already, the settings say so.
- The shelf stands on the taskbar, or beside it, and does not blur what is behind it.
- Yobu cannot paste into a program that runs as administrator: Windows does not let it. The copy is on the clipboard then, for `Ctrl+V`.
- `yobu.exe` in the folder of the programs is the same command line tool, `yobu.exe doctor` for example.

## When it is not smooth

Yobu can count what happens while you use it, and say where the time went:

1. Press `Win+R`, paste `%LOCALAPPDATA%\Programs\Yobu\yobu.exe smooth` and press Enter. A window with text comes up.
2. For half a minute use the shelf the way it was not smooth: open and close it a few times with its shortcut, scroll, search.
3. The report stands in that window, and is on the clipboard already. Paste it into a message or an
   [issue](https://github.com/oae/yobu/issues).

It has times and what makes a difference to them: the version of Windows, the graphics card and whether it is used, the size of the
screen, the power plan, how busy the computer was. Nothing of what you copied, typed or opened is in it, and nothing is sent.

- `Yobu` is the time that the shelf worked for a picture, `window` the time to bring it to Windows, and the rest is waiting for Windows.
- An opening *whose program had to start* takes longer: the shelf ends itself a minute after its last use, to take no memory. What looks
  for viruses may look at it each time.

## Building it

`scripts/build-windows.sh` makes `build/windows/Yobu-Setup.exe`, on Linux or on Windows. It needs Blood, clang, lld, cmake, ninja,
python3 and zstd, and Microsoft's C++ tools and Windows SDK: `$LIB` and `$INCLUDE` say where their libraries and headers are, as Visual
Studio sets them. An image for a plugin is only made on Linux, so on Windows three things have to be there already; the script says
which. `.github/workflows/ci.yml` does all of it for every change: it builds on Windows, runs the tests there, installs the result and
keeps `Yobu-Setup.exe` with the run for a week.
