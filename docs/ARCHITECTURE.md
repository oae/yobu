# Architecture

Yobu has four trust domains:

1. `yobu daemon` owns the encrypted store, search index, provider registry,
   clipboard monitoring, retention, and the private Unix control socket.
2. Built-in providers translate provider-specific records into a common item
   envelope: identity, provider, kind, title, subtitle, icon, preview, metadata,
   and declared actions.
3. Quickshell renders those envelopes and sends opaque action requests. It does
   not open the database or interpret clipboard payloads.
4. Third-party plugins run outside the daemon through Bubblewrap and speak
   newline-delimited JSON-RPC 2.0 over stdio. Their UI contribution is data,
   never executable QML.

## Provider contract

Every provider implements search, get, actions, and optional lifecycle hooks.
Results are stable opaque IDs with presentation data and action descriptors.
The initial built-ins are Clipboard and Applications. Unified search merges
provider-ranked candidates without forcing provider fields into the core.

## Clipboard pipeline

The daemon starts one-shot Wayland selection readers through `wl-paste` and
streams each result into a bounded Rust capture command. The transport is
replaceable; classification, validation, limits, encryption, retention, and
storage are all native Rust. Data is never accepted merely because its offered
MIME type says it is safe.

The built-in classifier covers image, link, text, code, color, emoji, and file
items, along with rich text, email, phone, data-URL, and oversize records. The
Wayland transport watches plain text, URI lists, and PNG independently. When a
selection exposes both plain paths and a structured URI list, capture gives the
URI list priority so the event produces one file record. Digest deduplication
also refreshes classification metadata when a newer classifier recognizes an
existing payload more accurately.

Capture limits are 2 MiB for text/HTML, 25 MiB for compressed images, 1 MiB
for URI lists, 32 MiB across a normal event, and an absolute 128 MiB for an
explicit one-time capture. Unknown binary capture is disabled. Exceeding a
normal limit creates a non-pasteable metadata-only entry with the offered MIME,
source, timestamp, and lower size bound. It expires after 24 hours.

Successful ingestion and clipboard mutations replace a payload-free generation
token under the private runtime directory. The resident QML process watches the
token only as invalidation state and issues a debounced query while visible;
clipboard contents never cross that notification channel.

## Storage and search

SQLCipher encrypts the entire persistent database. Its 256-bit random key is
stored through Secret Service, not in config or environment variables. FTS5
indexes bounded textual previews and user organization fields. Search never
decodes images or scans full payloads while the overlay opens.

Collections and tags are join tables. Favorites, collection membership, and
explicit pinning exempt an item from ordinary time/count/budget retention.

## Performance budget

- Overlay visible in under 100 ms p95 after the resident QML process starts.
- Search response under 25 ms p95 for 10,000 indexed records.
- No payload decode, OCR, desktop-file scan, or database migration on open.
- Preview/OCR work is asynchronous, bounded, cached, and cancelable.
- Image previews are decoded behind a serialized worker gate, resized to at
  most 640x480, and cached only for the current daemon session; Qt never loads
  the encrypted store's original multi-megabyte PNG as a card texture.
- Single-file URI selections can use the same bounded worker for a local image
  thumbnail or a short UTF-8 excerpt. Multi-file selections remain metadata-only
  and render as a dense filename stack without opening every referenced file.
- Remote URL metadata is an independently permissioned provider, not daemon
  authority. Its short-lived worker receives an opaque item ID, requests the
  bounded URL from the local daemon, performs a pinned public-HTTPS fetch, and
  publishes only bounded metadata plus a derived session thumbnail.
- QML layer-shell surfaces are bounded to the visible provider canvas; the
  closed window is a masked 1×1 surface and no full-monitor alpha dimmer is
  rendered.
