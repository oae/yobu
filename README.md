# Yobu

Yobu is a fast, secure desktop command surface for Wayland. Clipboard history
is its first rich provider, not its architectural boundary: applications ship
in v1, while commands, files, password-manager references, and third-party
providers can join through a constrained plugin protocol.

The interface is a standalone Quickshell/QML command canvas with a
Caelestia-inspired Material look. It reads Caelestia's generated palette when
available, but has no runtime dependency on Caelestia Shell.

## Current v1 surface

- Clipboard and Applications providers, plus a unified search view.
- Pano-parity image, link, text, code, color, emoji, and file classification,
  plus rich text, email, phone, data-URL, and safe oversize records.
- Favorites, colored collections, tags, automatic categories, manual titles,
  multi-select, copy, direct paste, delete, and clear-unpinned actions.
- Source application ID/name/icon with confidence; document and window titles
  are never captured.
- Bounded capture, safe oversized placeholders, local-only URI inspection,
  sensitive-source filtering, and a reserved sandbox boundary for opt-in local
  OCR (disabled until its review UI lands).
- SQLCipher storage with a random key held by Secret Service. If a secure key
  cannot be obtained, Yobu intentionally becomes memory-only for that session.
- Provider plugins as sandboxed JSON-RPC subprocesses with declarative cards
  and actions. Plugins cannot inject QML.

See [Architecture](docs/ARCHITECTURE.md), [Security](docs/SECURITY.md), and the
[plugin SDK](docs/PLUGIN-SDK.md) before extending the core.

## Design direction

The live QML combines the checked-in provider mockups with Paste's desktop
interaction model. Clipboard opens as a low, dense, edge-to-edge bottom shelf:
a horizontal visual timeline, rounded cards, contrast-safe content headers, quick-paste
SVG type badges, source application identity, real image thumbnails with local
dimensions/size metadata, and collection-like tabs. URL cards derive safe
host/path metadata locally and can optionally ask the separately permissioned
URL-preview provider for bounded remote titles, descriptions, and images. Code
cards compact blank lines in the visual preview and apply a bounded, single-pass
syntax highlighter; neither operation changes the stored clipboard payload.
A single click or Enter pastes, while right-click or Space opens metadata and
actions on demand. Clicking outside dismisses the shelf through Hyprland's
focus-grab protocol without creating a full-screen dimmer. All and Applications
retain the taller provider canvas with grouped results and an inspector. Every surface uses a
wallpaper-derived Caelestia palette, with harmonized per-content accents.
The translucent shelf and cards use a dedicated `yobu` layer namespace so
Hyprland can apply restrained background blur without affecting other
Quickshell surfaces.

The daemon publishes a payload-free generation token in its private runtime
directory after clipboard mutations. While the shelf is open, Quickshell
watches that token and refreshes the timeline immediately; opening the shelf
also performs a fresh query, so background copies never leave stale results.

Yobu never creates a full-monitor dimming layer. Its Wayland surface is only as
large as the visible canvas and collapses to a non-interactive 1×1 surface when
closed. This keeps video and compositor frame pacing stable on high-resolution
monitors.

| Unified providers | Clipboard focus |
| --- | --- |
| ![Unified Yobu provider surface](assets/mockups/unified-provider-surface.png) | ![Yobu Clipboard surface](assets/mockups/clipboard-provider-surface.png) |

## Install from source

Arch Linux dependencies:

```text
base-devel cargo quickshell wl-clipboard ydotool libsecret bubblewrap
```

Optional: `tesseract` for OCR.

```bash
./install.sh
```

The installer builds release mode, links the QML app and user unit, starts
Yobu under `graphical-session.target`, disables Caelestia's clipboard
keybindings and legacy watchers, and installs `Super+Shift+V`. It does not run
Caelestia's package installer and preserves cliphist's database.

Useful commands:

```bash
yobu show clipboard
yobu show all
yobu query --provider clipboard --query 'invoice'
yobu pause --minutes 10
yobu status
yobu doctor
```

Direct paste restores focus to the previously active Hyprland window, copies
the selected item, and emits `Ctrl+V` through the existing user ydotool daemon.
If focus restoration or ydotool is unavailable, Yobu safely falls back to copy
only.

Clipboard navigation follows the familiar Pano conventions: arrows move across
cards, typing searches, Tab/Shift+Tab cycles types, Backspace clears an empty
type filter, Ctrl+S toggles favorite, Alt switches favorites/all, Delete removes
the focused item, and Ctrl+1–9 activates a visible card. Ctrl+click or Ctrl+Enter
on a link copies it and opens it through the default browser. Mouse-wheel input
is translated into one-card horizontal motion with eased deceleration, while
touchpad pixel scrolling and pointer dragging stay direct.

## Configuration

The generated user config is `~/.config/yobu/config.toml`. Defaults retain 1000
unpinned items for 30 days under a 256 MiB soft budget. Metadata-only oversized
entries expire after 24 hours. The current provider canvases enter from the
bottom edge; additional directional layouts can be added without changing the
daemon or provider contract. URL cards use bounded, local-only parsing and can
be tuned live without restarting Yobu:

```toml
[url_preview]
enabled = true
show_raw_url = true
show_site_badge = true

[providers.url_preview]
enabled = true
network = false
```

Fresh installs keep provider network access off. Setting the provider's
`network` permission to `true` allows HTTPS-only Open Graph requests with
private-address rejection, pinned DNS, strict time/size/image limits, and a
session-only mode-0600 cache. The clipboard daemon itself never gets network
access.

## Development

```bash
cargo test
quickshell -p app
```

The repository includes installation, systemd, desktop metadata, an AUR-ready
PKGBUILD, architecture/security docs, and provider mockups under
`assets/mockups/`.
