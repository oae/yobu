# Security model

Yobu holds what was copied, starts applications, runs plugins and can answer
agents. What it is handed is hostile input: it assumes malformed images, deceptive
MIME types, enormous streams, malicious file URIs, secret material, applications
that only look like one you know, and compromised plugins are all plausible.

## Guarantees

- The long-running daemon and clipboard provider never perform network
  requests: their systemd unit allows Unix sockets only. The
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
  X tells programs a post's words only. With one more permission, off by
  default (`providers.x_pictures.network`), FxTwitter is asked for the picture:
  it is not part of X, and learns the number of the post and the address the
  question comes from. It is asked only about posts that X says have a picture.
  From its answer only an address on X's own picture host is asked, without
  following a redirect, and none of a post marked as sensitive. The settings
  window asks before it gives this permission.
- Yobu asks GitHub for a newer version of itself only when its user presses the
  button, or once a day when they switched that on (`updates.automatic`, off by
  default). The question has nothing in it but the name "Yobu" and what
  track is meant; the download, which file it is for: Windows, or Linux on which
  processor. `yobu-link` asks it, by the same rules as above and at three
  hosts only: `github.com`, and the two where GitHub keeps files.
  - Nothing it brings counts before the daemon, which has no network, has found
    its signature right: ECDSA on P-256, by the cryptography of the system. The
    signed list names the track, the version, the commit's time, and size and
    SHA-256 of each file. So whoever changes a file at GitHub after that cannot have
    Yobu install it, and an older version is not taken for a newer one.
  - There are two keys. Stable's private half is not on GitHub: each release is
    signed elsewhere, after it was built there. Nightly's is a secret of this
    repository that GitHub only gives to the job that publishes from `main`, so
    Nightly is as safe as the account. Neither track accepts the other's key.
  - What is installed is looked at once more right before. It runs as the user,
    asks for no more rights, and replaces only what Yobu's own installer put
    there. All of the old version is kept until the new one has answered, and
    comes back when it does not, also after a power cut: at the next sign-in.
  - What is not promised: a program that runs as you can change Yobu's files
    without any of this.
- SQLCipher is mandatory for persistent mode. Secret Service failure, or a
  history file that its key does not open or that is too damaged, triggers
  memory-only mode and a visible warning. The file is left as it is, but for
  "Clear history". One that was too damaged is tried again after five seconds,
  later at most every hour, and history goes back to it by itself, with what was
  copied meanwhile. One that the key does not open is tried when it is replaced,
  and at the next start.
- What cannot be read is first read again: at once, and then for some two
  seconds, each time from the disk and not from what the machine remembers of
  it. A fault that passes in that time costs nothing.
- A history file that stays damaged is not used any further: everything that can
  be read goes into a new encrypted file, which takes the place of the old one.
  Clips are gone, favourites too, if the page held their card. One that lost only
  its content, or the end of its preview, stays in the list and cannot be copied;
  copied again, it is whole, and still a favourite, or a secret, if it was one.
  Pictures whose text cannot be read are analyzed again. If the list of what is
  covered cannot be read, every text is covered until it is judged again, and so
  are, from then on, the pictures and files that nothing is known about. Damage to
  an index or to the search costs nothing. Meanwhile, some two seconds and one more
  for every 100 MB, the shelf gets no answer, and what is copied then can be missed.
- If something was lost, the shelf says what for a day, `yobu status` and the
  journal say so too, and the damaged file is kept beside the new one as
  `yobu.db-damaged`: with the same key, for its owner only, and for 14 days. It
  has everything the history had that moment, also clips that go from the history
  later because they are too old, or a secret whose time is over. Deleting a clip,
  clearing the history or forgetting what was found in pictures removes it at
  once, as does `uninstall.sh --purge`. If there is one already, it stays, and no
  second one is kept. Nothing in Yobu reads it.
- A new file needs as much free room as the history has. Without it the damaged
  file stays in use, if the clips can still be listed, and it is tried again after
  ten minutes or at the next start. So it is too if more than one clip in eight
  (and two more) cannot be read, where a short history may lose up to 18 (and two
  more) but not more than half, if tags or collections would be lost, and if the
  disk itself fails to read the file. Only when the disk still does after ten
  minutes is what it cannot read given up. If the clips cannot be listed either,
  history goes on in memory. So it is when the damage is in the first page, in
  the two that describe the tables, or in the one from which all clips are found;
  with one of the first three the file cannot be opened at all. A full disk, too
  little memory or a file that another program holds is no damage: it costs only
  what was being saved, and nothing moves to memory for it, unless the whole file
  is held when Yobu starts. The first start of a version that keeps something new
  needs some 200 KB of free room for that: without it history is in memory until
  the next start, and the file stays as it is.
- What was cleared or deleted, or was too old to keep, is gone from the file,
  with the text that was found in it, wherever the damage is: if a damaged page
  keeps it from being removed, the file is written anew without it. If that is
  not possible, the answer is an error. "Clear history" does this also for a
  file that is too damaged for anything else, and history then goes back to it.
  If favourites or collections cannot be read, it says so first and changes
  nothing; done again within a minute, it goes on without them. In memory-only
  mode with a history file that cannot be used, deleting a clip, clearing the
  history and forgetting what was found in pictures answer with an error that
  says that this went for the memory only: the file still has everything, and
  comes back with it when it can be opened. `uninstall.sh --purge` deletes it.
- What was found in a picture and cannot be saved is tried again every few
  seconds.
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
- The picture of an application is looked for, read and drawn by `yobu-lens` alone,
  because anybody can have written the file, and the word that leads to it. That
  word is a name in the folders of the icon themes or a whole path, and leads to
  a regular file of at most 512 KB that is a PNG or an SVG by what is in it. An
  SVG can name no other file and no address: the decoder has no way to open one.
  The shelf gets rows of pixels. An SVG that uses a part of itself again, or is
  longer than 64 KB, is drawn very small first: when that takes long or has too many
  shapes, it counts as none. One that is made to cost much keeps a core busy for
  three seconds at most in our tests, and the cards do not wait for it.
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
- The clipboard can be switched off: `[clipboard] enabled = false` in `config.toml`, outside of the encrypted store, so a
  locked keyring cannot undo it. Then not a byte of a copy is asked for, and nobody gets a clip from the daemon, the command
  line included. What was on its way in is dropped, the lens is ended, the previews are deleted, and nothing that was only in
  memory goes into the history file when the key comes. The history stays, encrypted, and can be cleared. A `config.toml` that
  is there and cannot be read may say this, so nothing is copied until it can be; the clips that there are can be used.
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
  handed to a plugin. An update that recognises
  more of them goes once through every text in the history, and the text found
  in pictures, in the background: a history of 230 MB took half a minute. Of a
  clip that lost its content its preview is looked at. If a damaged file cannot
  be replaced, a text that cannot be read stays as it was marked, and all are
  looked at again at the next start.
- All of a copied text is judged, up to the largest one that is kept. The first 16 KiB are judged before the clip is in
  the history. The rest follows in steps of about half a millisecond, so that the shelf never waits for it, and until its
  end the clip is covered: about 25 ms for 2 MB, or half a second if they are made up to take long. It can be pasted,
  starred and deleted meanwhile. That it waits is in the database, so a daemon that ends in between leaves it covered and
  goes on with it at the next start. Of a list of copied files only the first 16 KiB are judged.
- What looks like a secret is a guess from the text. In its first 16 KiB: private keys and the keys of well-known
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
- Behind the first 16 KiB a wrong guess would cover a whole log or book because of one line, so there only this counts:
  private keys with some of the key itself, the keys of well-known services, addresses with a password, webhooks, what
  stands behind `password =`, `password:` and the like on the same line, and behind the name of a token, an access key or
  a login what is random and has 16 characters or more. Of 4232 harmless texts from 20 KB to 4 MB (programs, manuals,
  licences, logs, tables, pictures as base64) 60 were covered by their first 16 KiB, and 16 more by the rest; on web pages
  about passwords and the source of pages it is one in twelve. Not recognised there: card numbers, IBANs, PINs, one-time
  codes, a password on the line below its label or made of several words, `password: harbour` without a digit or a mark
  (it is how translations say it), and tokens in JSON, `"access_token": "..."`, that have no known form.
- The shelf covers a sensitive card, pictures included: a lock and always eight dots, so not even the length is told.
  Only file cards keep their name. No preview is requested for a covered card, and the address of a sensitive link is
  never sent to `yobu-link`. The user can show one card at a time (eye button or Ctrl+H); choosing another card, tab or
  search, scrolling it away, 30 seconds or closing the shelf covers it again, closing also deletes its preview, and
  showing never marks the item as harmless. Covering guards against onlookers and screen sharing, not against programs
  of the same user: the text is in the shelf's memory.
- What is no secret can be covered by hand (Hide on the card, or Ctrl+H), and stays so when it is copied again. Unlike a secret
  such a clip can be shown for good (Ctrl+Shift+H while it is shown). Its text is judged for secrets before it shows.
- A search neither finds nor counts a covered clip, so nobody at the open shelf can guess what it says word by word. It is
  in the history, and under its kind, when nothing is typed.
- A sensitive item goes back to the clipboard with the `x-kde-passwordManagerHint` type, so that other clipboard
  managers can leave it out. Yobu's own `application/x-yobu-clip` beside it tells Yobu that this is its own clip.
- A plugin with code is machine code, which `yobu-plug` runs behind a wall of its own: it can read what it is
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
  Between a hostile plugin and you stand the kernel and the processor alone.
  What starts `yobu-plug` are Yobu's tests, `yobu doctor`, `yobu plugin build`, and the daemon when it reads a `plugin.json`, has your
  applications or threads put in order, or runs a text tool that you chose.
- **Text tools** are off until you have allowed them, also the ones that come with Yobu. A tool gets the text of one clip, after you chose it in the
  menu of that clip, and nothing else: no title, no application, no other clip. It never gets one that is hidden, that Yobu has not looked through
  yet, or in which it finds something like a password, wherever that stands in the text.
  - What the tool answers is shown to you with what is another than before, worked out by Yobu and not by the tool. It is pasted only once you
    have seen its end. If it looks like a password it stays covered until you uncover it.
  - It is in memory until you paste or copy it, or close the shelf. Then it becomes a clip that stays marked as written by a plugin, and
    so does every link in it: Yobu never looks one up and does not open it, also when you copy it from somewhere else later.
  - One kind of link can be opened: your own with less in it, as "Remove tracking" makes it. Yobu checks that itself: the same letters, with nothing but
    whole parts between the `?` and the `#` left out. A plugin cannot put anything into it that your link did not have. What it can do is
    leave out a part that mattered, so look at the result. Yobu does not look it up for a preview.
  - What is not promised: that the answer is right. A tool can change a number or a letter. The line below the result says what is
    another, and the places are marked.
- What you type in the search stays in Yobu, also at "Search all": the daemon looks through your clips for it, and Yobu's own window
  through your lists, applications and the titles of your threads. No plugin gets a word of it, none is started for it, and it stands in no
  log. One place is different and says so in its search field: what you type at **T3 Code threads** goes to T3 Code on this computer,
  from two letters on, so that it can look through the messages.
- **T3 Code threads** is off until you have allowed it and signed in. Yobu's own code asks T3 Code, with a few fixed calls that only
  read, and one more if you want to answer from Yobu; the code of the plugin gets the title, project, state and minutes of each thread and answers with their numbers in another order.
  - The page of T3 Code opens in your browser. Yobu takes only a sign-in for reading: one that can do more is given back at once, and
    Yobu says so. If T3 Code ends just then, Yobu goes on trying for five minutes; it keeps no such sign-in. It lies in the encrypted history file, counts as long as T3 Code says, today 30 days, and
    "Sign out" makes T3 Code forget it. If T3 Code cannot be reached then, the settings say so and Yobu tries again at the next opening. When you remove such a plugin there
    is no next opening: Yobu tries for five minutes, and after that T3 Code counts the sign-in, which nobody has any more, until its time is over.
  - **Answers to agents** need a second sign-in, which is off until you begin it in the settings. T3 Code has none that can only answer: this
    one could also start, message and stop agents, and one with "Full access" could change T3 Code's settings and your source control.
    Yobu uses it for one thing: to send the answer that you gave on the card. With it Yobu opens a session, reads that one question again to
    see that it is still the same, sends the answer once, and, when T3 Code refuses it, looks once more whether the question is still there. If the connection breaks
    or T3 Code has not answered after 20 seconds, Yobu says that nobody knows, and does not send it again. If
    you have closed the shelf and it was not sent, or may not have arrived, the shelf comes back to say so. Yobu's window keeps what you gave in memory
    until it was sent; if it was not, for ten minutes. Yobu
    never gives an agent a permission. An answer that looks like a password is sent only after a second yes. Your answers are in no file and no log of Yobu;
    T3 Code keeps them in the thread, and the agent hands them to its model. Whoever can read your unlocked history file can also read this sign-in there. "Sign out"
    makes T3 Code forget it. It is also given back when the sign-in for reading ends in any way, when T3 Code does not take it any more, and
    when you give Yobu another address for T3 Code.
  - Yobu goes to `127.0.0.1` or `[::1]` and nowhere else. The address is a number that nobody looks up, and no redirect is followed. This
    is plain HTTP, which never leaves the computer. Before the sign-in is sent the kernel is asked who listens there: it has to be the
    program that was there when you signed in: the same file, or after an update a file of that name in the same service. Another one gets nothing, and Yobu says so.
  - Your threads are in the daemon's memory until it ends, in no file and no log. They are fetched from when
    the shelf first shows them until it closes.
  - `yobu-link` runs as a service of its own for this, because the daemon has no network. It sees the files of the system as other programs
    do: hiding them from it would also hide who listens.
  - What is not promised: a program that runs as you can read your threads from T3 Code without Yobu. An update can put T3 Code at another
    place; then Yobu says that another program answers there, and you decide whether to sign in again.
- **Applications** is off until you have allowed it, also the one that comes with Yobu. The code of such a plugin gets the names,
  the search words and the kinds of your applications, and answers with up to six headings and a number for each application: its
  place. It does not get what you use, which windows are open, what you type, or where anything lies, and cannot start anything: Yobu
  does. What it leaves out stands behind the others, so it cannot hide an application. It can only put them in a bad order.
- An application's file is text from anywhere. It is read by the daemon, within limits (what goes beyond them, such as more than
  5,000 applications, is left out, and nothing says so), and no line of it ever gets to a shell: the
  words go to the program as they are. Only the file that was drawn starts: with the key goes a digest of what the card was made
  from, the file is read once more, and what has other bytes or lies elsewhere by then starts nothing. A card says when a file in
  your own folder stands in the place of one of the system ("changed by you"), or is only there: any program that runs as
  you can put one there, under any name and with any icon.
- An application is started by your systemd as a service of its own, never by Yobu itself, also when that fails. So it has none of
  Yobu's limits, and nothing of Yobu's: no descriptor, no variable but the token that lets its window come to the front. Only
  Yobu's own window can start one; the control socket cannot. Yobu writes nothing about what you start into its log or the journal.
  systemd does when it fails, and what a program writes about itself stands there too. How often you start each is kept in the encrypted history file, and Settings forgets it.
- What is not promised of applications: the digest is that of the file that describes one. The program, a script or its libraries may
  have changed, and so may its settings, its icon, the terminal it runs in and where programs are looked for. The same bytes at the
  same path count as the same application. A window can say that it belongs to any application, so Enter can lead to one that only
  calls itself so. While an application runs, other programs of yours can read its id in the name of its unit.
- What others wrote about their plugin, its `plugin.json`, is read behind the same wall, never by the daemon itself. A
  plugin without code is a list: nothing of it runs, but it can hold a harmful command to paste. So an entry is pasted only
  after all of it stood on the screen, sign by sign and in the order in which it is pasted, whatever its letters are: on its card,
  or else in a view of its own, up to the end.
- A plugin's folder is somebody else's word. Yobu reads only plain files that are the person's own, no links, no more than
  a plugin has and none longer than it may be, and each just once. Those bytes are judged, shown, hashed and, after a yes,
  kept: the images as a copy of Yobu's own, everything else in the encrypted history file. What happens to the folder
  while somebody looks, or later, changes nothing that runs; Settings says "changed" and asks again.
- A yes is good once: for the page that was shown last, for exactly those files, for the install as it was then, and only from
  the shelf that showed it. Another look, any change to a plugin, the end of the shelf or of the daemon make it void.
  What is allowed belongs to one install, which has a number that is never used again, and a turn that goes up with
  each change, so a late answer or click for something that was replaced or removed does nothing.
  "Allow" can be pressed only after every line of the page stood on the screen whole, with the shelf closed, which could lie over
  it. A held key, a key that comes too early and the second half of a double click do nothing. The page closes with the press; for
  half a second more, a press in the same place and the Enter key do nothing on the list behind it, unless an arrow key or Tab
  has led to another row.
- What does not come with Yobu may not look as if it did: ids under `app.yobu`, names like those of Yobu's own plugins and pages,
  and authors, names and buttons that sound like "Yobu", "Checked", "Verified", "Trusted", "Secret" or "Password" are refused, with
  look-alike letters too. Yobu knows the letters of the usual scripts that look like Latin ones; nobody knows all of them. So who
  made a plugin is always what its author wrote, and Yobu says "not checked" before it. The files of what
  comes with Yobu have to be the ones that this Yobu was built with.
  The groups of a list are words of every language, so they are judged less strictly, but all of them: none may read as a tab or a
  source of Yobu, or have "Yobu" as a word. What is refused is named by its line, never by its own words, which could speak
  inside of a sentence of Yobu's. The names and texts of the entries are not judged: on a card, whatever stands there is the
  plugin's own words.
- The name of a folder is no name of a plugin: Yobu writes `Folder “NAME”` for one without a usable `plugin.json`. Another folder
  cannot take the place of a plugin that was allowed by using its id: the folder it was allowed from comes first. Before the first
  yes nobody knows which of two folders with one id is meant: only the first can be allowed, and its page names the other
  one, between quotation marks that nothing in the name can end. When the files of an allowed plugin change, its page says what else is new: its name, its author, its folder, or that
  it is an older version.
- Nobody can see from an image what its code does. Yobu says where it comes from and what the wall lets it do, and nothing more: a
  plugin that was allowed can still give back a wrong text.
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
- The shelf does not use the control socket. When it is started the daemon hands
  it one end of a channel that has no name, and only there it takes what a
  person clicked on in Yobu's own window: allowing a plugin, switching it on or
  off, using what it offers. This keeps Yobu's own commands and helpers and
  every plugin away from that: they can only use the socket, and nothing that is
  said there makes anybody the shelf. No program that the shelf starts gets the
  channel, and another program cannot take a copy of it. It is no protection
  from a program that already runs as you: that one could change Yobu's files,
  press the keys for you, or start any program without Yobu.
- The control socket is mode 0600 in that private runtime directory and checks
  its peer's user ID. The event that tells the shelf to query again carries no
  item ID, MIME label, source, or clipboard content. URL-card labels always
  have a local parsing fallback. Remote metadata is requested only by the
  separately permissioned URL-preview helper and is kept in the private session
  cache.
- A theme is text from anywhere. It is read as at most 256 KB of names and
  colours: no code, no paths, nothing to fetch. Its file is called after letters
  and digits of its name only. It is written over another one only when the user
  was told the name of that one and says so. What is wrong with a theme is shown
  and never logged, as it repeats its words. No theme can hide a warning, a
  question, that a clip is covered, or why something is off: where its own
  colours have a contrast below 4.5 to 1, Yobu's own are used. The same goes for
  buttons that delete, below 3 to 1. The colours that Caelestia makes from the
  wallpaper are not a theme and are drawn as they are, but for the page where a
  plugin is allowed: what stands there can always be read.
- No program leaves a core dump or lets another process of the user attach to
  it, except `yobu ask-portal`: the settings portal does not answer a program
  that it may not look at. It runs for a moment, opens neither the history nor
  the clipboard, and only learns whether the desktop is dark. The units of the
  daemon and the shelf keep all of their memory out of swap, and SQLCipher wipes
  what it frees. A browser that is started for a link is a systemd unit of its
  own, so it is not bound by the limits of Yobu's.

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
