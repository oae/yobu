# Lists: plugins without code

A list is a plugin that offers things to choose from: symbols, kaomoji, HTTP codes, your own snippets. You open it, type
a word and get what you chose. In *Search all* its entries stand beside your clips and applications. It is data and nothing in it runs, so it is two files in one folder.

Put the folder into `~/.config/yobu/plugins`, or run `yobu plugin add FOLDER`, which looks through it first. Then open Settings,
Plugins: the page of the list shows all of its lines, and there you allow it. Yobu keeps its own copy of what you allowed. When you
change the file the page says so, and the old list goes on until you allow the new one. `yobu show NAME` opens a list by its `id`,
for a shortcut of your own.

`plugin.json`, at most 4 KiB, has exactly these fields:

```json
{
  "yobu": 1,
  "id": "dev.sample.arrows",
  "name": "Arrows",
  "by": "Sample",
  "version": "1.0.0",
  "about": "Arrows, found by their direction.",
  "list": "items.tsv"
}
```

- `id`: two parts or more with a dot between them, each of small letters, digits and `-`, together at most 64
  characters. `app.yobu` is for Yobu's own.
- `name`: at most 24 letters. `by`: at most 40. `about`: at most 200. None of them is empty, and all can be seen. A `name` or
  `by` that could be taken for Yobu's own, such as "Emoji", "Clipboard" or "Checked by", is refused.
- `version`: three numbers, such as `1.0.0`.
- `list`: always `items.tsv`.
- `icon` may be there too, with one of the marks that [PLUGIN-SDK.md](PLUGIN-SDK.md) names.

Nothing else may lie in the folder, and it and its files have to be your own and no links.

`items.tsv` has one entry a line, its fields separated by a tab. The first two are needed, the others may be empty or
left out at the end of the line:

| Field | What it is | Example |
|---|---|---|
| text | what you get, exactly | `→` |
| names | the first is shown; others behind `\|` are only searched | `right arrow\|sağ ok\|->` |
| words | more words that find it, separated by spaces | `next east` |
| group | the tab it stands under; empty means the one of the line above, `-` means none | `Arrows` |
| skin tones | only for an emoji: itself in the 5 tones from light to dark, separated by one space | |

In the text, and nowhere else, `\n` is a line break, `\t` a tab and `\\` a backslash. There are no comments, no quotes
and no line with titles.

## Examples

Here `⇥` stands for the tab.

```
→⇥right arrow|sağ ok⇥next east⇥Arrows
←⇥left arrow|sol ok⇥back west
¯\\_(ツ)_/¯⇥shrug⇥whatever dunno⇥Kaomoji
404⇥404 Not Found⇥missing gone page⇥Client errors
for f in *.png; do\n\techo "$f"\ndone⇥loop over pictures⇥bash shell for⇥Snippets
```

The text itself is found only when all of it is typed or pasted, and then it comes first. If people will type a part of it, say
that in the name or the words as well.

A name is what people type when they mean just this entry: give it a second and third one freely.

## Rules

Yobu takes a file whole or not at all, and says which line is wrong:

- UTF-8 without a byte order mark, at most 1 MB and 5,000 entries, each field at most 1,000 bytes.
- No empty line. Lines end with a line break only, not as on Windows.
- A text neither begins nor ends with a space or line break. One that ends with a line break can run as a command the
  moment it is pasted into a terminal.
- The first name has a letter or digit. The others can also be signs only, such as `!` or `:)`. No name has a `|` in it.
- No character that cannot be seen: no other space than the plain one, nothing that joins, separates or turns the
  direction of writing. The only exception are the emoji that Unicode itself builds with them, such as ❤️, 👩‍💻, 7️⃣ and
  🏴󠁧󠁢󠁥󠁮󠁧󠁿, exactly as `emoji-test.txt` writes them ("fully-qualified"). Yobu knows those of Unicode 18; a list with a
  newer one of this kind needs a newer Yobu. Persian or Hindi words that need a joiner have to be written without it.
- Skin tones are the text itself in the five tones and nothing else. An emoji of two people may have the 20 mixed ones
  after them.

A line break inside a text can still run the line before it. So a text with a line break, a tab or two spaces in a row
is shown as a whole before it can be pasted, and so is one that is too long for its card, or that has a word too long for one
of its lines. There Enter goes on by a screen and pastes once the end was to see for a moment. Prefer one short line.

## On the shelf

Every entry has a card: the text in the middle, its group above and its first name below. The six largest groups have a tab each, in
the order of the file, with at most 24 letters of their name; all entries are under All. Few groups with short names are best,
and none may be called like a tab or a source of Yobu's own, in whatever letters: "All", "Copied", "Favorites", "Clipboard",
"Clipboard History", "Search all", or have the word "Yobu" in it.

## Searching

Capital letters and accents do not matter, and neither does the dot of an i: `isirik` finds `ısırık` and `ISIRIK`. An
entry is found when each typed word begins one of its words.

First come the entries that have every typed word whole, then those where one only begins a longer word: `car` finds
`red car` before `carrot`. In both, what you used most stands first. Then come those whose whole name was typed, those
with a name that begins with it, those with the typed words in their names, and the others. What is still equal keeps
the order of the file: put what people mean most often at the top.

Signs count only when nothing else was typed: `!` finds the entry with the name `!`, and `plus!` is the same as `plus`.

## The emoji

`assets/plugins/emoji` is such a list and the example for all of this. `scripts/make-emoji.py` makes it from Unicode's
emoji and the names that CLDR has for them, with a short table of everyday words that CLDR lacks. It comes in English
and Turkish; for another language run the script with its code and build:

```bash
python3 -I scripts/make-emoji.py en tr de
```
