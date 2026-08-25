# Yobu

Yobu is a fast, secure clipboard surface for Wayland. Clipboard is the only
active provider for now; the core remains provider-neutral so future features
can be added without widening the current UI.

The interface is a standalone Quickshell/QML command canvas with a
Caelestia-inspired Material look. It reads Caelestia's generated palette when
available, but has no runtime dependency on Caelestia Shell.

## Current v1 surface

- A single clipboard provider rendered as a compact bottom shelf.
- Pano-parity image, link, text, code, color, emoji, and file classification,
  plus rich text, email, phone, data-URL, and safe oversize records. Ambiguous
  plain text uses embedded, offline Magika code-language detection.
- Favorites, colored collections, tags, automatic categories, manual titles,
  multi-select, copy, direct paste, delete, and clear-unpinned actions.
- Source application ID/name/icon with confidence; document and window titles
  are never captured.
- Bounded capture, safe oversized placeholders, local-only URI inspection,
  sensitive-source filtering, and embedded offline OCR/object indexing with a
  reviewable encrypted derived-data boundary.
- SQLCipher storage with a random key held by Secret Service. If a secure key
  cannot be obtained, Yobu intentionally becomes memory-only for that session.
- Dormant provider plugins remain sandboxed JSON-RPC subprocesses and cannot
  inject QML; they are not exposed by the current clipboard-only surface.

See [Architecture](docs/ARCHITECTURE.md), [Security](docs/SECURITY.md), and the
[plugin SDK](docs/PLUGIN-SDK.md) before extending the core.

## Design direction

The live QML combines the checked-in clipboard mockup with Paste's desktop
interaction model. Clipboard opens as a low, dense, edge-to-edge bottom shelf:
a horizontal visual timeline, rounded cards, contrast-safe content headers, quick-paste
SVG type badges, source application identity, real image thumbnails with local
dimensions/size metadata, and collection-like tabs. URL cards derive safe
host/path metadata locally and can optionally ask the separately permissioned
URL-preview helper for bounded remote titles, descriptions, and images. Code
cards show a bundled language icon and label, safely normalize visual
indentation, pretty-print complete JSON, and apply a bounded language-aware
syntax highlighter; none of these operations changes the clipboard payload.
A single click or Enter pastes, while copy, favorite, delete, and URL-open
actions appear as a hover overlay without moving the card's size metadata.
Clicking outside dismisses the shelf through Hyprland's focus-grab protocol
without creating a full-screen dimmer. The shelf uses a wallpaper-derived
Caelestia palette with harmonized per-content accents.
The translucent shelf and cards use a dedicated `yobu` layer namespace so
Hyprland can apply restrained background blur without affecting other
Quickshell surfaces.

The daemon publishes a payload-free generation token in its private runtime
directory after clipboard mutations. While the shelf is open, Quickshell
watches that token and refreshes the timeline immediately; opening the shelf
also performs a fresh query, so background copies never leave stale results.

Yobu never creates a full-monitor dimming layer. Its Wayland surface is only as
large as the visible canvas and collapses to a non-interactive 1×1 surface when
closed. Card bodies, generated textures, and preview state are unloaded after
the close animation while the small Quickshell engine stays warm for the next
hotkey. This keeps video and compositor frame pacing stable on high-resolution
monitors.

![Yobu clipboard shelf](assets/mockups/clipboard-provider-surface.png)

## Install from source

Arch Linux dependencies:

```text
base-devel cargo quickshell wl-clipboard ydotool libsecret bubblewrap
```

```bash
./install.sh
```

The installer builds release mode, links the QML app and user unit, starts
Yobu under `graphical-session.target`, disables Caelestia's clipboard
keybindings and legacy watchers, and installs `Super+Shift+V`. It does not run
Caelestia's package installer and preserves cliphist's database.

Magika, PP-OCRv5 Mobile, YOLOX-Nano, and ONNX Runtime are compiled into the
`yobu` executable. They
require no Python environment, model directory, runtime library, or network
access. Tagged releases provide GNU/Linux archives for x86-64 and ARM64; the
Quickshell app and bundled SVG icons remain normal files beside the binary.

Useful commands:

```bash
yobu show
yobu query --query 'invoice'
yobu pause --minutes 10
yobu status
yobu doctor
yobu settings
yobu vision status
```

Direct paste restores focus to the previously active Hyprland window, copies
the selected item, and emits `Ctrl+V` through the existing user ydotool daemon.
If focus restoration or ydotool is unavailable, Yobu safely falls back to copy
only.

Clipboard navigation follows the familiar Pano conventions: arrows move across
cards, typing searches, Tab switches between cards and search, Ctrl+Tab cycles
types, Backspace clears an empty type filter, Ctrl+S toggles favorite, Alt
switches favorites/all, Delete removes the focused item, and Ctrl+1–9 activates
a visible card. Ctrl+click or Ctrl+Enter on a link copies it and opens it through
the default browser. Mouse-wheel input is translated into one-card horizontal
motion with eased deceleration, while touchpad pixel scrolling and pointer
dragging stay direct.

## Configuration

The generated user config is `~/.config/yobu/config.toml`. Defaults retain 1000
unpinned items for 30 days under a 256 MiB soft budget. Metadata-only oversized
entries expire after 24 hours. The shelf uses an automatic orientation-aware
size:

```toml
edge = "right"
follow_focused_monitor = true
monitor = ""
```

Horizontal shelves span the monitor and are at most 460px tall; vertical
shelves span the monitor and are at most 460px wide. With
`follow_focused_monitor = false`, `monitor` selects a connected output by name;
a missing output safely falls back to the first available monitor.

URL cards use bounded, local-only parsing and can
be tuned live without restarting Yobu:

```toml
[url_preview]
enabled = true
show_raw_url = true
show_site_badge = true

[providers.url_preview]
enabled = true
network = false

[vision]
enabled = true
ocr_enabled = true
object_detection_enabled = true
analyze_local_image_files = true
pause_while_yobu_visible = true
```

The gear button opens a graphical editor for every current setting. Normal
search includes OCR text and COCO object labels; `ocr:query` and
`object:query` narrow the derived index. Existing images are never scanned
automatically—reindexing is an explicit Settings action.

Fresh installs keep helper network access off. Setting the URL-preview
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
PKGBUILD, architecture/security docs, and a clipboard mockup under
`assets/mockups/`.
