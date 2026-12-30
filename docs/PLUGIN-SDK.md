# Plugin SDK

Everything in Yobu but the clipboard is a plugin, also what comes with it. A plugin adds one thing. The simplest is a **list** of things to
choose from, which has no code and is described in [LISTS.md](LISTS.md). This page is about plugins with code: **text tools**, a text goes in and a text comes out,
looks for cards, **applications**, which puts the applications of the computer in order, and **threads**, which does the same with the
threads of T3 Code.

**Yobu does not use looks for cards yet.** The kit builds and tests them, and the wall that they will run behind is there.

All are written in Blood. They run as fast as Yobu's own code, and behind a wall: they have no files, no network, no clock and
no memory of what they saw before. Yobu does the rest: it draws, checks the answer, shows what changed, pastes and starts.

## From nothing to a button

It needs Blood 0.0.26, clang and lld, on Linux.

```bash
yobu plugin new sorter          # a sample that works; `yobu plugin new sorter look` for a look of cards
cd sorter
blood test
yobu plugin build               # build/plugin.json, build/x64.img, build/arm64.img
yobu plugin add build           # copies these three to ~/.config/yobu/plugins/dev.sample.lines
```

Then open Settings, Plugins. The page shows what the plugin can do and where it comes from, and **Allow** is there: only there,
never on the command line. A Yobu that cannot use the plugin says "Needs a newer Yobu." instead.

Change the code, build it and put the new files into the folder: the page says "changed", and the old plugin goes on until the new
one is allowed too. `yobu plugin list` says of every plugin whether it is on and what is wrong with it. `yobu plugin digest build`
prints 64 letters and digits that stand for exactly these files: the fingerprint that the page in Settings shows.

## plugin.json

At most 4 KB. All fields are needed but `icon`, and one that Yobu does not know is refused.

```json
{
  "yobu": 1,
  "door": 1,
  "id": "dev.sample.lines",
  "name": "Lines",
  "by": "Sample",
  "version": "1.0.0",
  "about": "Sorts the lines of a text and takes out the ones that are there twice.",
  "actions": [
    { "id": "sort", "label": "Sort lines", "for": ["text/lines", "code/lines"] }
  ]
}
```

| Field | What it is |
|---|---|
| `yobu`, `door` | 1. Another number needs another Yobu |
| `id` | two parts or more with a dot between them, of small letters, digits and `-`, at most 64 characters. `app.yobu` is Yobu's own |
| `name` | at most 24 letters |
| `by` | who made it, at most 40. Yobu says "not checked" behind it |
| `version` | three numbers |
| `about` | one or two sentences, at most 200 characters |
| `icon` | may be left out. `text`, or one of the languages that have a mark: `c`, `cpp`, `csharp`, `css`, `dart`, `docker`, `go`, `html`, `java`, `javascript`, `json`, `kotlin`, `lua`, `php`, `powershell`, `python`, `ruby`, `rust`, `shell`, `solidity`, `sql`, `swift`, `typescript`, `vue`, `zig` |
| `apps` | `true`, in place of `actions`: it puts the applications in order, see below |
| `threads` | `"t3code"`, in place of `actions`: it puts the threads of T3 Code in order, see below |
| `actions` | at most 16. `id` is the name of a function, `label` stands in the menu of a clip (`Ctrl+K`) and has at most 24 letters, `for` says which clips get it: `text`, `code`, `code/json` or another language, `url`, `color`, `emoji`, `html`, `email`, `phone`, `data-url`. With `/lines` behind it, only one of more than one line, and with `/coded` only one with a `%20` in it or that is the Base64 of a text: `text/lines`, `url/coded` |

What is there to be read must be readable: no characters that cannot be seen or that turn the direction of writing, no `id` or
`label` twice. A `name`, `by` or `label` that sounds like Yobu's own words is refused, look-alike letters included: "Yobu",
"Secret", "Checked", "Verified", "Password", "Trusted". So is the name of something that Yobu has itself, such as "Emoji" or
"Clipboard".

## The code

`main.blood` has a function for each action, with the name that `plugin.json` gives as its `id`:

```blood
/// The lines in the order of the alphabet.
pub fn sort(text: str) -> str fails { Failed } {
    let lines = text.lines()
    if lines.len() < 2 { fail Failed {} }
    lines.sort()
    std.text.join(lines, "\n")
}
```

`fail Failed {}` tells the person that nothing can be done with this text. Do that rather than give back something odd.

What it gives back is shown before anything happens with it, together with what Yobu found to be another than before. The person pastes
or copies it, or goes back; the clip stays as it was. The same text as before is told as "Nothing changed".

- A tool never gets a clip that is hidden or looks like a secret, a picture, a file, or more than 1 MB. It gets the text and nothing
  else: not where it was copied, not what other clips there are.
- An answer with a character that cannot be seen is refused unless the text had just as many of it, and one that turns the direction of
  writing always. So is one with links to more than 16 new sites.
- A tool that cannot do anything with a text fails with `Failed`. Any other failure counts, also an answer that is refused: after three in a day
  Yobu switches the plugin off.
- Yobu never looks up a link that a plugin wrote, and does not open it, unless it is the link that it got with less in it.
- [`plugins/text-tools`](../plugins/text-tools) is the one that comes with Yobu.

- A text has at most 1 MB, an answer 4 MB, and an action one second. A mistake that Blood finds, too little memory or too much time
  end the plugin, and nothing of its answer counts.
- **Only text in Blood is built**: no C, no assembler, no binary files, no other packages, and no options for the compiler or
  the linker. So everybody can build a plugin again from its source, and with the same clang and lld it is the same file.
- The images are for processors with x86-64-v3 or Armv8.2. On an older one Yobu says so. The one for ARM is built beside the
  other: try it on such a computer before you give it to others.

A look is one function `look` that says which parts of a card get a colour and what the card is called. Its `plugin.json` has
`looks` in place of `actions`: `for` with kinds and languages, like `code/json`, and `names` with all that it may call a card, kinds
and languages again, or `own` for the plugin's own name. It sees up to 24 cards at once, each as it is shown. One that goes on
working after its answer is ended.

## Applications

With `"apps": true` in place of `actions` a plugin fills the row of cards with the applications of the computer. It has one function:

```blood
pub fn arrange(all: Vec<Installed>) -> Vec<Placed>
```

| | |
|---|---|
| `Installed.name` | its name, in the person's language |
| `Installed.words` | other words it may be looked for by: what it is in general, and its keywords |
| `Installed.kinds` | its kinds, like `Network` or `Game`, from the [menu specification](https://specifications.freedesktop.org/menu-spec/latest/category-registry.html) |
| `Placed.which` | its number in `all`, from 0 |
| `Placed.group` | the tab it is under, or "" for none. At most six different ones, in the order in which they first come up |

That is all it gets: no path, no icon, not what is used most or which windows are open. Yobu shows the icons and the windows,
searches, puts what is used most first when somebody types, and starts the chosen one.

- One that is left out stands behind the others, without a heading. So a plugin cannot take one away.
- A number that is not there or comes twice, a seventh heading, or a heading that a list could not have either: the answer does not
  count. After three such answers in a day the plugin is switched off.
- At most 5,000 applications, 1 MB and one second. It is asked at every opening, so be quick: 1 ms is a good measure.

[`plugins/apps`](../plugins/apps) is the one that comes with Yobu, 25 lines with tests. Take a copy of that folder to begin with, and give
it an `id` and a `name` of your own. Its `door.blood` has the two types; `yobu plugin build` writes that file anew each time.

## Threads

With `"threads": "t3code"` in place of `actions` a plugin fills the row of cards with the threads of T3 Code. Its one function gives the
numbers of them, from 0, in the order in which they are shown:

```blood
pub fn arrange(all: Vec<Thread>) -> Vec<u64>
```

| | |
|---|---|
| `Thread.title`, `Thread.project` | what they are called there |
| `Thread.state` | `.Asks`, `.Permission`, `.Working`, `.Done`, `.Failed`, `.Stopped` or `.New` |
| `Thread.minutes` | since its last change |

The tabs are the projects, and Yobu makes them. One plugin at a time can show the threads of T3 Code. Yobu signs in, asks T3 Code, searches, draws the cards, opens the chosen thread and sends the answer to an agent. The plugin gets no message, no
question, no answer, no address and nothing that is typed. What it leaves out stands behind the others; a number that is not there or comes twice is as for applications.
[`plugins/t3-threads`](../plugins/t3-threads) is the one that comes with Yobu. A plugin for another app needs a Yobu that knows that app.

## What Yobu refuses in an answer

The result is not used, and the person reads why:

- it is empty, longer than 4 MB, or not UTF-8;
- it has characters that turn the direction of writing;
- it has a character that cannot be seen, unless the text had just as many of it.

An address in an answer is never looked up and has no "open", and neither has one at a site that the text did not name. That is
not about your plugin: a text could be carried away in an address. If your tool makes links, people have to paste them.
Only when the text is a link, and the answer is that link without some of the parts between its `?` and its `#`, it can be opened.

## What people see

- **Before**: what the plugin can do, in sentences that Yobu writes; its buttons; its files and where they lie; that nobody
  can read the code in them.
- **On a card**: the button of the first action that fits, or a small menu when there are several. A clip that is covered, a file,
  a picture and a text of more than 1 MB have none. No tool ever runs by itself.
- **After a click**: a new card before the old one with exactly the bytes of your answer, a sign for every line break and changed
  space, and a line that says what changed. Yobu works that line out itself. So change nothing that you were not asked to
  change: a trailing space that your tool drops will stand there.
- The original always stays. The result gets into the history when it is pasted or copied, with the name of the plugin.

After three failures in a day a plugin is switched off. The person can switch it on again.

## A plugin's folder

`~/.config/yobu/plugins/NAME/` with `plugin.json` and either `items.tsv` or images. The folder and its files have to be the person's
own and no links. Anything else in it, a README too, is refused with its name. Yobu keeps its own copy of what was allowed,
so a file that changes later changes nothing that runs.
