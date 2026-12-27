# Security model

Clipboard data is hostile input. Yobu assumes malformed images, deceptive MIME
types, enormous streams, malicious file URIs, secret material, and compromised
plugins are all plausible.

## Guarantees

- The long-running daemon and clipboard provider never perform network
  requests: their systemd unit allows Unix sockets and netlink only. The
  optional URL-preview helper, `yobu-link`, is disabled from
  network access by default and requires its own explicit config permission,
  which it checks itself.
  When enabled it allows only credential-free HTTPS on port 443, pins validated
  public DNS answers, revalidates redirects, bypasses proxies, and bounds time,
  response bytes, formats, dimensions, and redirect count. One private,
  link-local, documentation, NAT64, 6to4 or otherwise special address among a
  host's answers refuses the host. A YouTube, X or Reddit link is looked up at
  that site's own oEmbed address, a video by its name and an X post by its
  number alone. What a copied link of theirs says about who shared it is never
  sent, unless a shortened link leads there.
- SQLCipher is mandatory for persistent mode. Secret Service failure, or a
  history file that its key does not open or that is damaged all over, triggers
  memory-only mode and a visible warning; the file is left as it is. A page
  that cannot be read costs only the clips on it: the journal says how many.
- Capture uses streaming limits and never auto-decodes `data:` URLs. Unknown
  binaries are rejected by default. Raw image formats are not requested when a
  bounded compressed representation exists.
- Code inference is offline and limited to non-sensitive plain text. Only a
  2 KiB first/last-edge sample reaches the embedded Magika model; structured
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
  secret-like OCR result is not indexed: the derived result and the previews are
  deleted and the source item is marked sensitive. Inference errors use static codes so paths
  and payload fragments cannot enter logs or database error fields.
- Source metadata is restricted to application ID, friendly name, icon, and a
  confidence value. Window/document titles are forbidden.
- Password managers and configured sensitive applications are excluded before
  payload persistence, by window class or by application name. A picture from a
  screenshot tool (swappy, satty) is left out too when one of them has a window
  on the tool's workspace, or had the focus last before the tool. Not
  recognised: an excluded window on another monitor, or one that closed before
  the copy. What is on the clipboard when the daemon starts is never captured,
  because nobody can tell where it came from. Secret-looking entries are marked sensitive and never
  exposed to plugins without an explicit capability. An update that recognises
  more of them goes once through the first 16 KiB of every text in the history,
  and the text found in pictures.
- What looks like a secret is a guess from the first 16 KiB of the text: private keys and the keys of well-known
  services, passwords, PINs and one-time codes that a label gives away, addresses with a password, a token or a key in
  them, card numbers, IBANs, the words that restore a wallet, and a password alone in the clip that looks generated.
  Behind a label, what looks like code stays visible: a variable, a call, a path, a placeholder like `your-password`,
  and with them a password written that way, like `$ummer2026`.
  Not recognised without a label: a few words in a row, a code of digits, a list of recovery codes, and most passwords
  that a person can remember. `Lighthouse42!` and `Winter@2026` are covered, `Winter-2026`, `Winter.2026` and what looks
  like a tag, `Bug#12345`, are not. Rather covered than shown: random IDs, like that of a video, and short random names.
- The shelf covers a sensitive card, pictures included: a lock and always eight dots, so not even the length is told.
  Only file cards keep their name. No preview is requested for a covered card, and the address of a sensitive link is
  never sent to `yobu-link`. The user can show one card at a time (eye button or Ctrl+H); choosing another card, tab or
  search, scrolling it away, 30 seconds or closing the shelf covers it again, closing also deletes its preview, and
  showing never marks the item as harmless. Covering guards against onlookers and screen sharing, not against programs
  of the same user: the text is in the shelf's memory.
- A sensitive item goes back to the clipboard with the `x-kde-passwordManagerHint` type, so that other clipboard
  managers can leave it out.
- Plugins start with no network, no home directory, a private `/tmp`, and hard
  CPU/address-space/file/process limits. The v1 runtime rejects all requested
  filesystem grants until a user-approved grant store exists. Item content
  remains behind opaque handles by default.
- The coming kind of plugin is machine code, which `yobu-plug` runs behind a wall of its own: it can read what it is
  asked, write its answer and end. No file, no network, no other program, no clock (on ARM from Linux 6.12 on). The wall
  is up before its first instruction, and what runs is the copy whose digest was looked at, whatever happens to the file
  meanwhile. Nothing else of Yobu, its environment or the login name is in its memory or its registers. It cannot be
  traced or dumped, and it ends with whoever started it. When it crashes the system's log gets nothing of it. What it can
  still do: draw random numbers, see the model of the processor and on which of its cores it runs, wait, and leave lines
  in the system's log with bytes of its own choice, by asking the kernel for something that it may not. On x64 two old
  things that the kernel does in the processor's place write more there: 32 bytes and the end of the plugin, or 8 bytes,
  up to five times in two minutes, and it goes on. No program can switch that off for itself. It shares the
  processor's core with other programs, as every program does. A plugin for cards answers with numbers only, so it cannot
  change what a card says; it may remember the cards it saw until the shelf closes, and has nobody to tell but that log.
- Logs include operational IDs and sizes only. Payloads, queries, URIs, titles,
  clipboard hashes, and keys are not logged.
- Image cards request thumbnails lazily. Image dimensions are validated before
  decoding (8192 px per side and 20 megapixels maximum), decoding happens in
  `yobu-lens`, never in the daemon or the shelf, and the shelf receives only a
  derived image at the size it paints. Publication is atomic
  under the user's mode-0700 runtime directory with mode 0600. The cache is
  cleared whenever the daemon starts and never enters persistent storage or
  logs; the encrypted original is never materialized as a preview file.
- Code-card prettification and language-aware highlighting are local and
  bounded to the existing 1,200-character preview; indentation cleanup and
  valid-JSON formatting never mutate the encrypted payload used by copy or
  paste actions.
- The control socket is mode 0600 in that private runtime directory and checks
  its peer's user ID. The event that tells the shelf to query again carries no
  item ID, MIME label, source, or clipboard content. URL-card labels always
  have a local parsing fallback. Remote metadata is requested only by the
  separately permissioned URL-preview helper and is kept in the private session
  cache.
- No program leaves a core dump or lets another process of the user attach to
  it. The units of the daemon and the shelf keep all of their memory out of swap,
  and SQLCipher wipes what it frees. A browser that the shelf starts for a link
  gets a systemd scope of its own, so it is not bound by the unit's limits.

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
