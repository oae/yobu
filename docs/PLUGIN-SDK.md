# Plugin SDK

A plugin adds one thing to Yobu. What Yobu uses today is a **list** of things to choose from, which has no code and is
described in [LISTS.md](LISTS.md). This page is about plugins with code: **text tools**, a text goes in and a text comes out, and
looks for cards.

**Yobu does not use plugins with code yet.** The kit builds and tests them, and the wall that they will run behind is there, but no
card has a button of a tool so far, and no plugin gets a clip. What stands here in the present tense about buttons, answers and
results is what a tool can count on once they are there.

A tool is written in Blood. It runs as fast as Yobu's own code, and behind a wall: it has no files, no network, no clock and
no memory of the text before. Yobu does the rest: it draws the button, checks the answer, shows what changed and pastes.

## From nothing to a button

It needs Blood 0.0.22, clang and lld, on Linux.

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
    { "id": "sort", "label": "Sort lines", "for": ["text", "code"] }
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
| `actions` | at most 16. `id` is the name of a function, `label` stands on the button and has at most 24 letters, `for` says which clips get it: `text`, `code`, `url`, `color`, `emoji`, `html`, `email`, `phone`, `data-url` |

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

## What Yobu refuses in an answer

The result is not used, and the person reads why:

- it is empty, longer than 4 MB, or not UTF-8;
- it has characters that turn the direction of writing;
- it has a character that cannot be seen, unless the text had just as many of it.

An address in an answer is never looked up and has no "open", and neither has one at a site that the text did not name. That is
not about your plugin: a text could be carried away in an address. If your tool makes links, people have to paste them.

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
