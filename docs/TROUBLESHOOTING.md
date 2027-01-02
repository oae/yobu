# When something does not work

Find your problem below. When it is not there, or the answer does not help, [report it](#report-a-problem).

## Which Yobu is this?

Open the settings with the gear button, then *About*: the version, the build and its day. *Copy details* puts all of it on your clipboard, to
paste into a message. Yobu 0.3.0 and later look for a newer version on the same page, when you press *Check now* or once a day when you have
switched on *Update automatically*. For an older one see [Install](../README.md#install).

## An update does not work

Nothing is replaced before all of the new version is there and its signature is right. If the new one then does not start, or the computer goes
off meanwhile, the version before it comes back, at the latest when you sign in again.

- **No connection to GitHub**: Yobu tries again by itself when *Update automatically* is on, or press *Check now*.
- **The update has the wrong signature**: what came is not the file that was released, or not all of it. Press *Check now* and then *Update* again. If it stays like that,
  [report it](#report-a-problem), and do not install the file by hand.
- **The update did not start**: the new version gave no answer or could not be installed, so the one before it is there. *Check now* and then
  *Update* try it once more; by itself Yobu waits for the version after it, at the latest when the same one has failed twice.
- **There is no *Update* button**: Yobu only replaces itself where its own installer put it. A package is updated by your package manager, and on a
  Mac you drag the new one over the old one.
- **It says that your clips are only in memory**: an update would lose them. See [The history is gone after a restart](#the-history-is-gone-after-a-restart).

## The shortcut does nothing

Yobu opens with `Super+Shift+V` on Linux, `Win+Alt+V` on Windows and `⌘⇧V` on a Mac.

1. Is Yobu running? Its sign is in the tray, or in the menu bar on a Mac. If not, start Yobu again: from the Start menu, from
   *Applications*, or on Linux with `systemctl --user start yobu`.
2. Another program may have these keys. Click the sign to open the shelf, then the gear button, and choose others under *General, Shortcut*. It
   says there when some are taken.
3. On Linux, Hyprland has to know the shortcut. `yobu toggle` in a terminal opens the shelf without it: when that works, see
   [Installation](INSTALL.md) for the lines that Hyprland needs. They belong in every other desktop's own settings for shortcuts, too, with the
   command `yobu toggle`.

## Nothing is pasted

The clip is on your clipboard all the same: press `Ctrl+V`, or `⌘V` on a Mac.

- **Windows**: no program can paste into one that runs as administrator.
- **Mac**: Yobu has to be allowed under *System Settings, Privacy & Security, Accessibility*. macOS asks anew after an update, because Yobu
  is not signed yet. If Yobu is on that list and it still does not work, take it off the list and add it again.
- **"Another program took the clipboard"**: something else copied at the same moment. Try again.
- In the settings, *General, Direct paste* has to be on.

## Something I copied is not there

- A copy that a password manager marks as secret is never read.
- Nothing is kept from programs that stand in the settings under *Plugins, Clipboard, Ignored applications*.
- Very large copies show as a note only. The limits are there too, under *More*.
- After 30 days or 1,000 clips the oldest go. You can change both there. Favourites stay.
- `yobu pause` stops Yobu from keeping copies for ten minutes, or until `yobu resume`.

## The history is gone after a restart

Your history is encrypted, and your system keeps the key. Without the key Yobu keeps what you copy only until it ends, and says so.

- **Linux**: you need a program that keeps secrets, such as `gnome-keyring` or KeePassXC with its Secret Service, and it has to be unlocked.
  `yobu doctor` says whether Yobu finds one.
- **Mac**: macOS asks whether Yobu may use its key, and asks again after an update. Choose *Always Allow*.

## Pictures are not found by their text

Turn on *Image search* in the settings under *Plugins*. The page says how many pictures are done. Yobu works on them while the shelf is
closed. It reads Latin letters only.

## Links show no title or picture

*Link previews* under *Plugins* are off until you allow them, because the site sees the visit. Some sites give nothing to
programs: then the card has the name of the site and the address.

## An application is missing

*Applications* under *Plugins* has to be on. On Linux, Yobu shows what has a desktop entry, as other launchers do. A program without one is not
listed.

## Threads of T3 Code do not show

T3 Code has to run on the same computer. If you installed it anew, sign in again: settings, *Plugins*, *T3 Code threads*.

## It is not smooth

Run `yobu smooth` and use the shelf for half a minute. The report says where the time went, and has nothing of what you copied or typed in
it. [Yobu on Windows](WINDOWS.md#when-it-is-not-smooth) says how that goes there.

## Ask Yobu itself

`yobu doctor` says what Yobu needs and does not find. On Windows it is `%LOCALAPPDATA%\Programs\Yobu\yobu.exe doctor`, on a Mac
`/Applications/Yobu.app/Contents/MacOS/yobu doctor`. On Linux `journalctl --user -u yobu -e` shows what Yobu said when something went wrong. What you
copied, typed or opened never stands there.

## Report a problem

[Open an issue on GitHub](https://github.com/oae/yobu/issues/new?template=problem.yml), and paste the line from *Copy details*. Say what you
did, what you expected and what happened instead. **Everybody can read it**, so look at your pictures first: the shelf shows what you copied.
