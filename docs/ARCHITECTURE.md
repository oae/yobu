# Architecture

Yobu has four trust domains:

1. `yobu daemon` owns the encrypted store, search index, provider registry,
   clipboard monitoring, retention, and the private Unix control socket.
2. The clipboard provider translates captures into a common item envelope:
   identity, provider, kind, title, subtitle, icon, preview, metadata, and
   declared actions.
3. Quickshell renders those envelopes and sends opaque action requests. It does
   not open the database or interpret clipboard payloads.
4. Third-party plugins run outside the daemon through Bubblewrap and speak
   newline-delimited JSON-RPC 2.0 over stdio. Their UI contribution is data,
   never executable QML.

## Provider contract

Every provider implements search, get, actions, and optional lifecycle hooks.
Results are stable opaque IDs with presentation data and action descriptors.
Clipboard is the only active provider. The envelope remains provider-neutral,
but neither alternate-provider routing nor a unified result canvas is exposed.

## Clipboard pipeline

The daemon starts one-shot Wayland selection readers through `wl-paste` and
streams each result into a bounded Rust capture command. The transport is
replaceable; classification, validation, limits, encryption, retention, and
storage are all native Rust. Data is never accepted merely because its offered
MIME type says it is safe.

The built-in classifier covers image, link, text, code, color, emoji, and file
items, along with rich text, email, phone, data-URL, and oversize records. Exact
structured matches take precedence. Remaining non-sensitive plain text is
sampled at a bounded 1 KiB from each edge and passed to one resident Magika
session. Its model and ONNX Runtime are embedded in the daemon, perform no
network access, and may promote ambiguous text to code while supplying a
provider-neutral language identifier. Existing short-code heuristics remain a
fallback when the model declines or is unavailable. The Wayland transport
watches plain text, URI lists, and PNG independently. When a
selection exposes both plain paths and a structured URI list, capture gives the
URI list priority so the event produces one file record. Digest deduplication
also refreshes classification metadata when a newer classifier recognizes an
existing payload more accurately. Language and detector confidence live in a
cascading side table; opening an existing database never scans or reclassifies
historical payloads.

Capture limits are 2 MiB for text/HTML, 25 MiB for compressed images, 1 MiB
for URI lists, 32 MiB across a normal event, and an absolute 128 MiB for an
explicit one-time capture. Unknown binary capture is disabled. Exceeding a
normal limit creates a non-pasteable metadata-only entry with the offered MIME,
source, timestamp, and lower size bound. It expires after 24 hours.

Successful ingestion and clipboard mutations replace a payload-free generation
token under the private runtime directory. The resident QML process watches the
token only as invalidation state and issues coalesced, latest-result-wins queries
over the private Unix socket while visible; clipboard contents never cross the
notification channel and search does not spawn a process per keystroke.

## Storage and search

SQLCipher encrypts the entire persistent database. Its 256-bit random key is
stored through Secret Service, not in config or environment variables. FTS5
indexes bounded textual previews and user organization fields. Search never
decodes images or scans full payloads while the overlay opens. Code previews
are prettified from their already bounded stored preview as items are
serialized; copy and paste always read the original encrypted payload.

Collections and tags are join tables. Favorites, collection membership, and
explicit pinning exempt an item from ordinary time/count/budget retention.

## Local image understanding

The daemon embeds PP-OCRv5 Mobile detection/recognition and YOLOX-Nano ONNX
models. A single low-priority worker loads them lazily, processes bounded image
jobs serially, and pauses while the shelf or settings window is active. Direct
clipboard images and, when explicitly enabled, a single verified local image
file are eligible. The worker never enumerates directories or follows links.

Derived OCR text and normalized object labels are stored beside the encrypted
item in cascading tables and indexed by FTS5. Searches are unified by default;
`ocr:` and `object:` restrict matching to one derived field. Card summaries
contain only an OCR-presence flag and the three highest-confidence labels. Full
OCR text is fetched only when the bounded analysis panel opens. Suspected secret
text deletes derived results and marks the source item sensitive.

Analysis is revision guarded: recopying an item while a job runs makes the old
result ineligible for publication. Startup returns interrupted jobs to the
queue. Enabling analysis affects new captures only; historical indexing is an
explicit, cancelable settings action. Model files are compile-time resources,
not release-archive sidecars, and the daemon has no download path.

## Performance budget

- Overlay visible in under 100 ms p95 after the resident QML process starts.
- Search response under 25 ms p95 for 10,000 indexed records.
- No payload decode, OCR, desktop-file scan, or payload-scanning migration on open.
- Preview/vision work is asynchronous and bounded. Bulk queued work is
  cancelable; the current inference finishes and is discarded if settings make
  it ineligible.
- QML keeps only the visible card delegates plus one neighboring card on each
  side, reuses delegates by stable item ID, and instantiates only each card's
  relevant body type.
- A two-slot preview broker deduplicates local thumbnail requests. Generated
  image textures are decoded at their painted size and dropped when the shelf
  closes; the daemon's private runtime cache remains the source of reuse.
- Image previews are decoded behind a serialized worker gate, resized to at
  most 640x480, and cached only for the current daemon session; Qt never loads
  the encrypted store's original multi-megabyte PNG as a card texture.
- Single-file URI selections can use the same bounded worker for a local image
  thumbnail or a short UTF-8 excerpt. The filename remains visible independently
  of that session preview. Multi-file selections type-check at most 64 local
  handles without reading contents, remain metadata-only, and render a dense
  filename stack with distinct file/folder icons.
- A single-directory URI is opened with `O_DIRECTORY | O_NOFOLLOW` only to verify
  its type and local-filesystem boundary. The daemon does not enumerate it; QML
  renders a metadata-only folder card from the existing URI envelope.
- Remote URL metadata is an independently permissioned helper, not daemon
  authority. Its short-lived worker receives an opaque item ID, requests the
  bounded URL from the local daemon, performs a pinned public-HTTPS fetch, and
  publishes only bounded metadata plus a derived session thumbnail.
- The QML layer-shell surface is bounded to the visible clipboard shelf; the
  closed window is a masked 1×1 surface, its heavy content is unloaded after
  the dismiss animation, and no full-monitor alpha dimmer is rendered.
