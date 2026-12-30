# Yobu on Windows

For Windows 10 and 11 on a PC with a 64-bit Intel or AMD processor of the last ten years (AVX2). `Yobu-Setup.exe` is all
you need. It wants no administrator and no other program. There is no release yet: until then it is with the newest run of
[CI](https://github.com/oae/yobu/actions/workflows/ci.yml?query=branch%3Amain), as the artifact `Yobu-Setup`, for whoever is signed in to GitHub.

## Installing

Start `Yobu-Setup.exe`. It asks nothing: when it is done the shelf opens. Windows may first say that it does not know the
program, because it is not signed: *More info*, then *Run anyway*. If you would rather be sure, build it yourself (below).

`Win+Alt+V` opens and closes the shelf. Other keys can be chosen in its settings under General, Shortcut; `Win+V` stays with
Windows' own history. The rest is as on Linux, see [Keys](../README.md#keys).

A newer `Yobu-Setup.exe` is started in the same way, over the old one. History and settings stay.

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

## Building it

`scripts/build-windows.sh` makes `build/windows/Yobu-Setup.exe`, on Linux or on Windows. It needs Blood, clang, lld, cmake, ninja,
python3 and zstd, and Microsoft's C++ tools and Windows SDK: `$LIB` and `$INCLUDE` say where their libraries and headers are, as Visual
Studio sets them. An image for a plugin is only made on Linux, so on Windows three things have to be there already; the script says
which. `.github/workflows/ci.yml` does all of it for every change: it builds on Windows, runs the tests there, installs the result and
keeps `Yobu-Setup.exe` with the run for a week.
