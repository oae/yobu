# Installation and rollback

This is about Yobu on Linux. For Windows see [Yobu on Windows](WINDOWS.md), for a Mac [Yobu on a Mac](MAC.md).

The short way takes the newest release:

```bash
curl -fsSL https://raw.githubusercontent.com/oae/yobu/main/get.sh | sh
```

`get.sh` downloads the archive for this machine from GitHub, compares it with the checksum beside it, and runs the `install.sh` that is in it.
From version 0.3.0 on Yobu can also bring its newer versions itself: [Updates](../README.md#updates). That is the same `install.sh`, but it only
replaces what is there, switches nothing off in Caelestia, and adds nothing to a Hyprland file without Yobu's block.

Add `-s -- v0.3.0` behind `sh` for that version, or `-s -- remove` to run its `uninstall.sh` instead. What it downloaded is gone when it ends.

`./install.sh` builds Yobu, unless it is in a release archive, and installs it for the current user. It can be run
again at any time. Nothing is changed until the programs are there and can start on this machine. All files are then written
beside the old ones and put in place by a rename, so a full disk or Ctrl+C leaves the version that was there as it was. At the
end the daemon starts anew: an open shelf or settings window closes with the old one.

It installs:

- `~/.local/bin/yobu`, and `yobu-shelf`, `yobu-lens`, `yobu-link` and `yobu-plug` in `~/.local/lib/yobu/`
- the plugins that come with Yobu, in `~/.local/lib/yobu/plugins/`
- `yobu.service` in `~/.config/systemd/user/`, enabled. The shelf has no unit file: when it is needed the daemon has
  systemd start it, as `yobu-shelf-….service`, which is gone when the shelf is
- the desktop entry and two icons, one of them for the tray, in `~/.local/share/`
- `~/.config/yobu/config.toml`, only if there is none

An update that Yobu brings itself goes to the folder `update` in `~/.local/state/yobu/` and is deleted there when it runs. What it knows about the
newest version is beside that in `updates.json`. Until the new version has answered, `yobu-mend.service` in `~/.config/systemd/user/` stands ready to
bring the old one back at the next sign-in.

With Caelestia it also edits, between marked lines or by one entry:

- `~/.config/caelestia/hypr-user.lua`: the `-- BEGIN yobu (managed)` / `-- END yobu (managed)` block with the
  shortcut and the layer rule (blur, and no compositor animation, because the shelf moves itself). The keys are
  `Super+Shift+V`, or those that were chosen in Yobu's settings: the daemon writes them to `~/.local/state/yobu/shortcut`
  and the block reads them there, so they stay after Hyprland reads its files again.
  The shortcut is Hyprland's global shortcut `yobu:toggle`, which the daemon registers; `yobu toggle` does the same
  from a script or in another compositor
- `~/.config/caelestia/hypr-vars.lua`, if it exists: Caelestia's own clipboard shortcuts are switched off
- `~/.local/state/caelestia/dots-state.json`, if it exists: Caelestia's `clipboard` component is switched off
  (only for Caelestia CLI 1.x; the file of CLI 2.0 is left alone, because there the component is only a list of packages)

If this machine tracks the two Lua files in `~/code/homelab`, the tracked copies get the same edits. cliphist's
watchers are stopped; its database is not touched.

Without a folder `~/.config/caelestia` nothing of that happens, and cliphist goes on as it was. The same block for Hyprland is then in
`~/.config/yobu/hyprland.lua`, and you load it with one line in your own `~/.config/hypr/hyprland.lua`:

```lua
pcall(dofile, os.getenv("HOME") .. "/.config/yobu/hyprland.lua")
```

An older Hyprland with a `hyprland.conf` takes `bind = SUPER SHIFT, V, global, yobu:toggle` instead. Other keys are then changed there, not in
Yobu's settings.

## Coming from the Rust and Quickshell version

The same script replaces it: the links to the old checkout, the `~/.config/quickshell/yobu` link and
`yobu-ui.service` go away. The settings, the history and its key stay where they are. The old version ran from links
into its checkout, so run `./install.sh` right after updating that checkout.

The first start builds a search index once, which takes a moment longer. Images that the old version has read keep the
text it found; `yobu vision reindex` reads them again, with far fewer mistakes.

## Going back to an older version

Run `./install.sh` of the older version. The history, its key, favorites and collections stay as they are, and what was copied
meanwhile is there too: an older version leaves alone what it does not know, and the plugins that you allowed are there again
when the newer one comes back.

- A version without the page Plugins does not know that the clipboard can be switched off: it keeps what you copy, also if it
  was off here. To keep nothing, stop it with `systemctl --user disable --now yobu.service`.
- Changing a setting takes those out of `config.toml` that Yobu does not have any more. The first installation of a version with
  plugins therefore keeps a copy, `~/.config/yobu/config.toml.before-plugins`. Copy it over `config.toml` to have them again.
- `~/.local/lib/yobu/yobu-plug` and `~/.local/lib/yobu/plugins/` stay behind. Nothing uses them, and you can delete them.

## Removing it

`./uninstall.sh`, or the line above with `-s -- remove` behind `sh`, removes only the files and marked blocks above, and switches Caelestia's clipboard back on. It does
not delete `config.toml`, `~/.local/share/yobu/yobu.db`, its Secret Service key or cliphist data. Pass `--purge` only
when you intentionally want Yobu's local database removed, with a damaged one that may be kept beside it and the copies of
plugins that you allowed; the keyring entry must still be removed from the system secrets UI. The folders in
`~/.config/yobu/plugins` always stay.

## Packages and releases

`packaging/aur/PKGBUILD` builds a package, with the compiler as a checksummed source. It installs the programs, their
plugins and the unit only: enable `yobu.service` and add the shortcut and layer rule yourself (copy the block from
`scripts/integrate-hyprland.py`).

A release archive is this repository without its sources: `install.sh` finds the programs in `build/` and does not
build anything, the rest is as described above. The programs are for x86-64 (v3: Haswell and Zen or newer) and ARM64
(Armv8.2), built on Ubuntu 24.04 (glibc 2.39). `yobu-plug` is static, and building it needs the C library's static
archive (Fedora has it in `glibc-static`); building the plugins that come with Yobu needs lld. The others need Cairo, Pango and libxkbcommon. OpenSSL is inside `yobu`, because
distributions differ in the version they have: a fix in OpenSSL therefore needs a new release of Yobu. The `.sha256` file
beside an archive is for `sha256sum --check`.

### Making a release

1. Set `RELEASE` in `pkg/base/paths.blood`, commit and push.
2. Tag that commit and say what is new. The message becomes the text of the release:

   ```bash
   git tag -a v0.3.0 -m 'Yobu 0.3.0' -m '- What is new'
   git push origin v0.3.0
   ```

3. When it is published, sign it. Before that no Yobu finds it:

   ```bash
   git fetch --tags && scripts/sign-release.sh v0.3.0 < KEY
   ```

   `KEY` is the private key of the Stable track, and better comes from a password manager through a pipe than from a file. The script fetches the
   files that were published, looks whether they are from this tag, and puts the signed list beside them. To take back a release that turns out to
   be bad, delete it with its tag: without its `yobu-update.json` no Yobu finds it any more, but `get.sh` takes the highest version that is there.
4. Put the new version into the download links of `README.md`, `docs/WINDOWS.md` and `docs/MAC.md`. They name it
   because GitHub's links to the latest release leave out pre-releases, and every 0.x is one.

`.github/workflows/release.yml` builds and tests both architectures, the installer for Windows and the application for the
Mac, installs the archives on Arch, Debian and Fedora,
runs `scripts/e2e.sh` with the released programs, and publishes only when all of that worked. A tag that does not match
`RELEASE` stops it. *Run workflow* on GitHub does the same without publishing and keeps the archives with the run.

`.github/workflows/nightly.yml` does the same each night for what is on `main`, if something has changed, and puts it at the release `nightly`.
It signs with a key of its own, `YOBU_NIGHTLY_KEY`, a secret of the environment `nightly`, which only `main` may use. So set `RELEASE` to the next
version soon after a release: whoever has Nightly goes back to Stable with the next one that is newer.

A new key for Stable takes two releases. The first is signed with the old key and has the new point in `pkg/base/updates.blood` and a new name for the
list (`LIST` in `pkg/link/update.blood`, and in the scripts), but is published with a list under the old name. All after it have only the new name:
a Yobu that knows only the old key passes them over, as if they were not signed yet, and finds the first one, as long as it is among the ten newest.
