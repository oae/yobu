# Security model

Clipboard data is hostile input. Yobu assumes malformed images, deceptive MIME
types, enormous streams, malicious file URIs, secret material, and compromised
plugins are all plausible.

## Guarantees

- No application feature performs network requests. URLs are parsed only; no
  DNS, HEAD, title, OpenGraph, or favicon lookup occurs.
- SQLCipher is mandatory for persistent mode. Secret Service failure triggers
  memory-only mode and a visible warning.
- Capture uses streaming limits and never auto-decodes `data:` URLs. Unknown
  binaries are rejected by default. Raw image formats are not requested when a
  bounded compressed representation exists.
- File URIs store the URI, never the file. Inspection uses `lstat` and
  `O_NOFOLLOW`, rejects symlinks, devices, sockets, FIFOs, traversal, and known
  remote filesystems.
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
  Qt sees the file (8192 px per side and 20 megapixels maximum), publication is
  atomic, and the plaintext compressed image exists only under the user's
  mode-0700 runtime directory with mode 0600. The cache is cleared whenever
  the daemon starts and never enters persistent storage or logs.
- Live UI invalidation contains only a random generation token in that private
  runtime directory. It carries no item ID, MIME label, source, or clipboard
  content. URL-card labels come only from local URL parsing; remote metadata is
  never requested.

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
