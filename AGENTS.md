# Yobu agent handoff

Yobu is a standalone, provider-driven desktop command surface. It deliberately
does not modify or fork Caelestia Shell. The Rust daemon owns capture, encrypted
storage, search, provider actions, and plugin isolation; Quickshell owns only
the presentation layer.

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
- Plugins are out-of-process JSON-RPC programs started through Bubblewrap.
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
rtk cargo fmt --check
rtk cargo clippy --all-targets -- -D warnings
rtk cargo test
rtk bash -n install.sh uninstall.sh scripts/*.sh
rtk git diff --check
```

Use Conventional Commits. Never commit generated databases, clipboard
contents, secrets, runtime sockets, or captured application/session data.
