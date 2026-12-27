# Yobu agent handoff

Yobu is a standalone, provider-driven desktop command surface. It deliberately
does not modify or fork Caelestia Shell. It is five Blood programs: the daemon
`yobu` owns capture, encrypted storage, search, provider actions, and plugin
isolation; `yobu-shelf` owns only the presentation layer; `yobu-lens` decodes
images and runs the models; `yobu-link` is the only one that uses the network;
`yobu-plug` runs the code of one plugin, with nothing within reach.

Read `docs/BUILD-CONTRACT.md` before changing code: packages, socket protocol,
rules for the code, and the compiler bugs to write around. Blood is pre-alpha
and pinned to 0.0.22: `workspace.blood` has the version, and
`scripts/ci-setup.sh` and `packaging/aur/PKGBUILD` have its checksums.
Use only what Yobu needs: Blood's own `std` and `pkg/*`, no community packages.

## Non-negotiable invariants

- Prefix every workstation command with `rtk` as required by
  `~/.codex/RTK.md`.
- Do not introduce network access into the daemon. Network-capable providers
  require an independent, default-off permission and must pin public DNS,
  reject local/private destinations, bound redirects/time/bytes/decoding, and
  keep derived data in the private session cache.
- Clipboard MIME labels and file URIs are untrusted. Keep bounded streaming,
  `O_NOFOLLOW`, local-filesystem checks, and metadata-only oversize entries.
- Never log clipboard payloads, search text, file paths, window titles,
  credentials, database keys, or plugin messages containing user data.
- Keep SQLCipher enabled by default. If Secret Service is unavailable, use the
  explicit memory-only degraded mode; never silently create a plaintext DB.
- What runs before the first instruction of a plugin's image, and in which order,
  is part of its wall: `docs/BUILD-CONTRACT.md`, "Plugins". Each rule of it has a
  test in `scripts/e2e/plug.py` that fails without it.
- The plugins of today are out-of-process JSON-RPC programs started through Bubblewrap.
  They receive opaque item handles unless a granted capability requires more.
  Do not allow plugins to load QML or inject code into the shell.
- The core data model is provider-neutral. Do not add provider-specific fields
  to the shared item schema; use typed metadata and declared actions.
- Favorites, colored collections, and tags are many-to-many and must survive
  normal retention cleanup.
- Keep the legacy cliphist database untouched. Migration is an explicit future
  operation, never an install side effect.
- Keep overlay surfaces bounded to the visible command canvas. Do not restore
  a full-monitor alpha dimmer; the closed layer must remain masked and 1×1 so
  high-resolution video and compositor frame pacing are unaffected.
- Keep visual previews lazy and session-only. Validate compressed dimensions,
  publish atomically under the mode-0700 runtime directory, use mode 0600 and
  `O_NOFOLLOW`, and clear previews on daemon startup.
- Live desktop integration and the tracked Archer snapshot must remain
  identical after deliberate Hyprland changes.

## Validation

Run before committing:

```bash
export BLOOD_QUERY_V2_COLD=1 BLOOD_TOOLCHAIN_AUTO=0
rtk proxy scripts/build.sh
rtk proxy scripts/build-test-plugins.sh
rtk proxy blood check
rtk proxy blood lint pkg
rtk proxy blood lint kit
rtk proxy blood test --timeout=20
rtk proxy scripts/e2e.sh
rtk bash -n install.sh uninstall.sh scripts/*.sh
rtk git diff --check
```

Keep `BLOOD_QUERY_V2_COLD=1`: without it 0.0.22 can link stale objects. `blood`
is in `~/.blood/bin`. The tests start the real `build/yobu-plug` with the plugins in
`build/test-plugins`. `scripts/e2e.sh` runs the built programs together in a sandbox of
their own; `scripts/e2e.sh measure` prints memory, wake-ups and times.
Tests use made-up data, private sockets and their own runtime folder, never the
live clipboard, database, keyring or session.

Use Conventional Commits. Never commit generated databases, clipboard
contents, secrets, runtime sockets, or captured application/session data.
