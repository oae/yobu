# Yobu agent handoff

Yobu is a launcher that remembers what was copied: one surface that searches
clips, applications, emoji, lists and the threads of agents, and pastes, starts
or answers. It runs on Linux, Windows and Macs, and stands alone: it does not
modify or fork Caelestia Shell. It is five Blood programs: the daemon
`yobu` owns capture, encrypted storage, search, provider actions, and what
plugins are allowed; `yobu-shelf` owns only the presentation layer; `yobu-lens`
decodes images and runs the models; `yobu-link` is the only one that uses the
network; `yobu-plug` runs the code of one plugin behind a wall.

Read `docs/BUILD-CONTRACT.md` before changing code: packages, socket protocol,
rules for the code, and the compiler bugs to write around. Blood is pre-alpha
and pinned to 0.0.26: `workspace.blood` has the version, and
`scripts/ci-setup.sh` and `packaging/aur/PKGBUILD` have its checksums.
Use only what Yobu needs: Blood's own `std` and `pkg/*`, no community packages.

## Non-negotiable invariants

- Prefix every workstation command with `rtk` as required by
  `~/.codex/RTK.md`.
- Do not introduce network access into the daemon. Network-capable providers
  require an independent, default-off permission and must pin public DNS,
  reject local/private destinations, bound redirects/time/bytes/decoding, and
  keep derived data in the private session cache.
- One exception to that, for an app of this computer that the person signed Yobu
  in to (today T3 Code, `pkg/link/local.blood`): `yobu-link` may speak plain HTTP
  to `127.0.0.1` or `[::1]`, written as numbers and never looked up, without
  following a redirect, and only while the program at the other end is the one
  that was there at the sign-in. It makes the calls that `pkg/link/t3.blood` has,
  which only read, with a sign-in that can do no more, and stores nothing.
- One call sends something: the answer to an agent's question. It needs a second
  sign-in, off by default, which can do more than that because T3 Code has none
  that cannot. Use it for that call and what belongs to it, and nothing else: to
  open the session, to read that one question before and after a refusal, and to
  sign out. The answer is what the person gave on the shelf to the question that
  stood there; it is sent once, never again by itself, and only while T3 Code
  still has that very question. Permissions that an agent asks for are never
  given by Yobu.
- Yobu updates itself, by itself only when the person has switched that on (off by
  default), else when they press the button. `yobu-link update` asks GitHub and no
  one else, and sends nothing about the person, the computer or the clips. Nothing
  that it brings is read, unpacked or run before `yobu` has found its signature
  right, with the key of the chosen track from `pkg/base/updates.blood`. No
  setting, variable or argument changes the keys, the addresses or that check.
  Stable's private key never goes to GitHub, into a file, a log or a message. What
  was there comes back when a new version does not answer.
- Clipboard MIME labels and file URIs are untrusted. Keep bounded streaming,
  `O_NOFOLLOW`, local-filesystem checks, and metadata-only oversize entries.
  A copy that a password manager marks is not read.
- Never log clipboard payloads, search text, file paths, window titles,
  credentials, database keys, or the text, answer or addresses of a plugin.
- Keep SQLCipher enabled by default. If Secret Service is unavailable, use the
  explicit memory-only degraded mode; never silently create a plaintext DB.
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

## Plugins

They are built in steps. There today: the wall and what starts it (`yobu-plug`,
`Run`, `Awake`), the reader of `plugin.json`, the kit, the way in for a text
(`Door`), lists, installs, Allow, the shelf's own channel, sources, marks and
`abilities.blood`, applications (`apps.blood`, `start.blood`), the threads of
T3 Code (`threads.blood`, `answer.blood`, `yobu-link threads`) and text tools
(`made.blood`, in the daemon and in the shelf). A text tool is the only thing
that gets a clip: one, after a click. Else the daemon starts `yobu-plug` to read
a `plugin.json`, as `yobu doctor` and `yobu plugin build` do, and to have
applications or threads put in order while the shelf is open there. Still to
come: looks of cards.
These rules hold for whoever builds them:

- Only the clipboard is built in, and with it, until they can be plugins, code
  and colours, link previews, picture search and the look into copied files.
  Everything else is a plugin with the same `plugin.json`, wall and Allow, also
  what comes with Yobu. A plugin gets no right that another one could not ask
  for.
- The code of a plugin is a Blood image that runs only in `yobu-plug`: a new
  process for each question, or one awake beside the open shelf for looks of
  cards. Seccomp leaves it read on 0, write on 1 and the end. Nothing of the
  image runs before the wall is up, and its digest is taken of a sealed copy. If
  the wall cannot be raised, no plugin runs. Do not add a system call, a second
  way to run code, or text to an answer for cards.
- What happens before the first instruction of an image, and in which order, is
  part of its wall: `docs/BUILD-CONTRACT.md`, "Plugins". Each step has a test in
  `scripts/e2e/plug.py` that fails without it; do not change one without the
  other.
- A text tool gets the text of one clip after a click; what another ability hands
  over stands in one sentence on Allow. Every piece is checked for secrets
  itself, over its whole length, before it is handed over. Never hand over a
  covered clip, a title, an application or what is typed in the search. No code
  of a plugin runs while the shelf is closed.
- The daemon parses nothing that a plugin wrote: `plugin.json` is read behind the
  wall as well. `Door` is the only way in for a text. Only a list, which has no
  code, is checked by it, once, before it is allowed.
- Only the files whose digest was allowed run. Permissions, sign-ins and answers
  are taken only over the channel that the daemon gives the shelf at its start,
  after a key or click on what was completely drawn; never by the command line, a
  setting, `show` or an event. The channel goes to no child program.
- Whatever is allowed belongs to one install (number and turn), never to an id
  alone. The turn goes up before its processes are ended. What a late answer,
  key, timer or paste was meant for is checked when it comes, not assumed.
- What a plugin made is marked for good. An address or a new host from it is
  never looked up or opened by itself. One exception: the person's own link with
  nothing but whole parts between its `?` and its `#` left out, as Yobu itself
  finds (`yobu.base.is_shorter`), has an "open" for a click. It is not looked up,
  and a link that a plugin wrote before does not become the person's this way.
- Abilities are listed in `pkg/daemon/abilities.blood`; a new one touches no
  other. Yobu's own code does the powerful part.
- Do not let a plugin draw. Yobu lays out and draws, all cards have one size.

## Validation

Run before committing:

```bash
export BLOOD_QUERY_V2_COLD=1 BLOOD_TOOLCHAIN_AUTO=0
rtk proxy scripts/build-plugins.sh
rtk proxy blood check
rtk proxy blood lint pkg
rtk proxy blood lint kit
rtk proxy blood lint plugins
rtk proxy scripts/build.sh
rtk proxy scripts/build-test-plugins.sh
rtk proxy blood test --timeout=20
rtk proxy scripts/test-plugins.sh
rtk proxy scripts/e2e.sh
rtk bash -n install.sh uninstall.sh scripts/*.sh
rtk git diff --check
```

Keep `BLOOD_QUERY_V2_COLD=1` for these: it builds all from the source. `blood`
is in `~/.blood/bin`. `scripts/build-plugins.sh` writes
`pkg/base/shipped.blood`, without which nothing compiles. The tests start the
real `build/yobu-plug` with the plugins in `build/test-plugins`, so both are
built before them. `scripts/e2e.sh` runs the built programs together in a
sandbox of their own; `scripts/e2e.sh measure` prints memory, wake-ups and times.
Before a release, and before a change goes to `main` that can cost speed or memory
(storage, what runs while waiting, drawing), also run
`rtk proxy scripts/figures.sh build OLD`, where the folder `OLD` has the programs
as they were: it compares both with the figures in `README.md`, which have to hold.
The same goes for a second reader. Other changes need neither.
Tests use made-up data, private sockets and their own runtime folder, never the
live clipboard, database, keyring or session.

Use Conventional Commits. Never commit generated databases, clipboard
contents, secrets, runtime sockets, or captured application/session data.
