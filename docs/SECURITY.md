# Security model

Clipboard data is hostile input. Yobu assumes malformed images, deceptive MIME
types, enormous streams, malicious file URIs, secret material, and compromised
plugins are all plausible.

## Guarantees

- The long-running daemon and clipboard provider never perform network
  requests. The optional URL-preview helper is disabled from
  network access by default and requires its own explicit config permission.
  When enabled it allows only credential-free HTTPS on port 443, pins validated
  public DNS answers, revalidates redirects, bypasses proxies, and bounds time,
  response bytes, formats, dimensions, and redirect count.
- SQLCipher is mandatory for persistent mode. Secret Service failure triggers
  memory-only mode and a visible warning.
- Capture uses streaming limits and never auto-decodes `data:` URLs. Unknown
  binaries are rejected by default. Raw image formats are not requested when a
  bounded compressed representation exists.
- Code inference is offline and limited to non-sensitive plain text. Only a
  2 KiB first/last-edge sample reaches the embedded Magika session; structured
  types are never overridden, inference failures are nonfatal, and neither
  payloads nor inference inputs are logged. Historical entries are not scanned
  when the classifier is added or upgraded.
- File URIs store the URI, never the file. Inspection uses `lstat` and
  `O_NOFOLLOW`, rejects symlinks, devices, sockets, FIFOs, traversal, and known
  remote filesystems. A single regular local file may be previewed lazily:
  supported images are bounded to 16 MiB, 8192 px per side, and 20 megapixels;
  UTF-8 text is bounded to 256 KiB and suppressed when it resembles a secret.
  Derived image previews live only in the private session cache.
- OCR and object detection run offline in one low-priority worker using embedded
  models. Inputs are limited to supported compressed images, 16 MiB for local
  files, 25 MiB for direct captures, 8192 px per side, and 20 megapixels. Local
  files are opened with `O_NOFOLLOW`, checked for a local filesystem, and
  revalidated after reading. Analysis never enumerates a copied directory.
- Derived OCR and object terms are stored only in SQLCipher-backed tables (or
  the memory-only degraded store) and cascade with their source item. The UI
  receives only bounded summaries until the user opens analysis details. A
  secret-like OCR result is not indexed: the derived result is deleted and the
  source item is marked sensitive. Inference errors use static codes so paths
  and payload fragments cannot enter logs or database error fields.
- Source metadata is restricted to application ID, friendly name, icon, and a
  confidence value. Window/document titles are forbidden.
- Password managers and configured sensitive applications are excluded before
  payload persistence. Secret-looking entries are marked sensitive and never
  exposed to plugins without an explicit capability.
- Plugins start with no network, no home directory, a private `/tmp`, and hard
  CPU/address-space/file/process limits. The v1 runtime rejects all requested
  filesystem grants until a user-approved grant store exists. Item content
  remains behind opaque handles by default.
- Logs include operational IDs and sizes only. Payloads, queries, URIs, titles,
  clipboard hashes, and keys are not logged.
- Image cards request thumbnails lazily. PNG dimensions are validated before
  decoding (8192 px per side and 20 megapixels maximum), decoding is serialized,
  and Qt receives only a derived image capped at 640x480. Publication is atomic
  under the user's mode-0700 runtime directory with mode 0600. The cache is
  cleared whenever the daemon starts and never enters persistent storage or
  logs; the encrypted original is never materialized as a preview file.
- Code-card prettification and language-aware highlighting are local and
  bounded to the existing 1,200-character preview. Clipboard text is escaped
  before the UI adds restricted colour markup; indentation cleanup and
  valid-JSON formatting never mutate the encrypted payload used by copy or
  paste actions.
- Live UI invalidation contains only a random generation token in that private
  runtime directory. It carries no item ID, MIME label, source, or clipboard
  content. URL-card labels always have a local parsing fallback. Remote metadata
  is requested only by the separately permissioned URL-preview helper and is
  kept in the private session cache.

## Huge and deceptive items

An oversize stream produces a 24-hour metadata-only placeholder with no Paste
action. “Capture once” is available only while the same clipboard owner still
offers the item, requires confirmation, writes encrypted chunks, stops at an
absolute 128 MiB, and disables automatic preview/OCR. The current v1 UI exposes
the placeholder but deliberately leaves the confirmation flow disabled until
the owner-token check can be guaranteed end to end.

## Reporting

Do not include real clipboard payloads or database files in a security report.
Describe the source application, offered MIME types, byte counts, and a minimal
synthetic reproducer.
