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
  history file that its key does not open or that is too damaged, triggers
  memory-only mode and a visible warning; the file is left as it is until the
  next start, but for "Clear history".
- A damaged history file is not used any further: as soon as a damaged page is
  noticed, everything that can be read goes into a new encrypted file, which
  takes the place of the old one. The journal says so, and how many clips could
  not be read. They are gone, favourites too, if the page held their card. One
  that lost only its content stays in the list and cannot be copied; copied
  again, it is whole, and still a favourite, or a secret, if it was one. Damage
  to an index, to the search or to what else is made from the clips costs no
  clip, but some pictures may have to be analyzed again to be found by their text.
  What was found in a picture and cannot be saved is tried again every few
  seconds.
- This needs as much free room as the history has. Without it the damaged file
  stays in use, if the clips can still be listed, and it is tried again after
  ten minutes or at the next start. If they cannot, or if more than one clip in
  eight (and two more) cannot be read, history goes on in memory and the file is
  left alone. So it is when the damage is in the first page or in the two that
  describe the tables: such a file cannot be opened at all. A full disk or a
  file that another program holds is no damage: it costs only what was being
  saved, and nothing moves to memory for it, unless the whole file is held when
  Yobu starts.
- What was cleared or deleted, or was too old to keep, is gone from the file,
  with the text that was found in it, wherever the damage is: if a damaged page
  keeps it from being removed, the file is written anew without it. If that is
  not possible, the answer is an error. "Clear history" does this also for a
  file that is too damaged for anything else, and history then goes back to it;
  a favourite that cannot be read is lost with it. In memory-only mode with a
  history file that cannot be used, deleting a clip, clearing the history and
  forgetting what was found in pictures answer with an error that says that this
  went for the memory only: the file still has everything, and comes back with
  it when it can be opened. `uninstall.sh --purge` deletes it.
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
  deleted and the source item is marked sensitive. Inference errors use static
  codes so paths and payload fragments cannot enter logs or database error
  fields.
- Source metadata is restricted to application ID, friendly name, icon, and a
  confidence value. Window/document titles are forbidden.
- A copy that its program marks as one nobody should store, with the type `x-kde-passwordManagerHint`, is left alone:
  text, picture or file, not a byte of it is asked for, and nothing of it is kept, on disk or in memory. What the mark
  says is not asked either, so any value counts. Nothing takes its place: when the password manager empties the
  clipboard, it stays empty. The shelf shows the cards it showed before, and choosing one puts that clip on the clipboard
  instead of the password. Marked copies from before this rule stay in the history, covered.
  These set the mark on Linux:
  - KeePassXC, on what it copies ([Clipboard.cpp](https://github.com/keepassxreboot/keepassxc/blob/develop/src/gui/Clipboard.cpp)).
  - 1Password, since 8.11.2, on what is copied out of the app
    ([release notes](https://releases.1password.com/linux/stable/8.11.2/)).
  - Bitwarden's desktop app, also on names and other fields
    ([arboard_backend.rs](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/core/src/clipboard/arboard_backend.rs)).
    Its browser extension [does not](https://community.bitwarden.com/t/linux-prevent-passwords-from-being-stored-in-clipboard-manager-history/94231).
  - Firefox, since 142, on passwords copied from its password page and on **everything** copied in a private window, or in
    any window if it is set to never remember history ([bug 1701974](https://bugzilla.mozilla.org/show_bug.cgi?id=1701974),
    [nsTransferable.cpp](https://github.com/mozilla-firefox/firefox/blob/main/widget/nsTransferable.cpp)).
  - Chromium, since 159, on passwords copied from its password manager and on what is copied in an Incognito window
    ([commit 6b7c450](https://github.com/chromium/chromium/commit/6b7c45030f62b75a5957dbeca5bc9d69a4673e2e)).

  Not recognised: a marked copy that another clipboard program offers again without the mark. It is then a copy like any
  other, covered only if it looks like a secret. And of two programs under Xwayland that copy within a few milliseconds,
  Hyprland may hand out the text of the second for that of the first, before the mark of the second is known.
- Password managers and configured sensitive applications are excluded before
  payload persistence, by window class or by application name. A picture from a
  screenshot tool (swappy, satty) is left out too when one of them has a window
  on the tool's workspace, or had the focus last before the tool. Not
  recognised: an excluded window on another monitor, or one that closed before
  the copy. What is on the clipboard when the daemon starts is never captured,
  because nobody can tell where it came from. Secret-looking entries are marked sensitive and never
  exposed to plugins without an explicit capability. An update that recognises
  more of them goes once through the first 16 KiB of every text in the history,
  and the text found in pictures. If a damaged file cannot be replaced, a text
  that cannot be read stays as it was marked, and all are looked at again at the
  next start.
- What looks like a secret is a guess from the first 16 KiB of the text: private keys and the keys of well-known
  services, passwords, PINs and one-time codes that a label gives away, addresses with a password, a token or a key in
  them, card numbers, IBANs, the words that restore a wallet, and a password alone in the clip that looks generated.
  Behind a label, what looks like code stays visible: a variable, a call, a path, a placeholder like `your-password`,
  and with them a password written that way, like `$ummer2026`.
  A clip of at most 300 bytes that does not look like code counts as a note, and there almost anything behind a label
  is covered: `pass 1234`, `pass=123`, `password: kahve`, `My password is kahve`, `wifi: kahve1234`,
  `login bob / hunter2`, `admin:1234`, a door code, `mysql -u root -p1234`. It knows labels in ten languages, with and
  without accents, and most typing mistakes in them. In a text of at most 4096 bytes that is no code each short line
  with a digit in it is judged the same way. For a longer one, and there for a word without a digit behind
  `password:`, only the stricter rules above count. In a note these stay visible: words that say there is no password
  or what it has to be, `password: required`, words about passwords, `password settings`, and a word without a digit
  behind a label with a capital and a blank, `Password kahve`, or, when it has less than eight letters, behind the
  name of a network, `wifi: welcome`. These words are lists: a password that is one of them, like `password: hidden`,
  is not covered. Rather covered than shown: a search like `parola film`, and a harmless code whose purpose is not in
  such a list.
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
  managers can leave it out. Yobu's own `application/x-yobu-clip` beside it tells Yobu that this is its own clip.
- Plugins start with no network, no home directory, a private `/tmp`, and hard
  CPU/address-space/file/process limits. The v1 runtime rejects all requested
  filesystem grants until a user-approved grant store exists. Item content
  remains behind opaque handles by default.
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
