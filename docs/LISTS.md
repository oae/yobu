# Lists: plugins without code

A list is a plugin that offers things to choose from: symbols, kaomoji, HTTP codes, your own snippets. You open it, type
a word and get what you chose. It is data and nothing in it runs, so it is two files in one folder.

`plugin.json`, at most 4 KiB, has exactly these fields. `list` is always `items.tsv`:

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

`items.tsv` has one entry a line, its fields separated by a tab. The first two are needed, the others may be empty or
left out at the end of the line:

| Field | What it is | Example |
|---|---|---|
| text | what you get, exactly | `→` |
| names | the first is shown; others behind `\|` are only searched | `right arrow\|sağ ok` |
| words | more words that find it, separated by spaces | `next east` |
| group | the heading it stands under; empty means the one of the line above | `Arrows` |
| other forms | variants of the text, separated by one space, such as the skin tones of an emoji | |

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

The text itself is not searched. If people will type it, as they do `404`, say it in the name as well.

## Rules

Yobu takes a file whole or not at all, and says which line is wrong:

- UTF-8 without a byte order mark, at most 1 MB and 5,000 entries, each field at most 1,000 bytes.
- No empty line. Lines end with a line break only, not as on Windows.
- A text neither begins nor ends with a space or line break. One that ends with a line break can run as a command the
  moment it is pasted into a terminal.
- Every name has a letter or digit. A name cannot have a `|` in it.
- No character that cannot be seen: no other space than the plain one, nothing that joins, separates or turns the
  direction of writing. The only exception are emoji that are built with them, such as ❤️, 👩‍💻, 7️⃣ and 🏴󠁧󠁢󠁥󠁮󠁧󠁿.
  Persian or Hindi words that need a joiner have to be written without it.

A line break inside a text can still do that with the line before it. Look at every text of a list that you did not
write, above all when it is one of commands.

## Searching

Capital letters and accents do not matter, and neither does the dot of an i: `isirik` finds `ısırık` and `ISIRIK`. An
entry is found when each typed word begins one of its words. First come those whose whole name was typed, then those
whose name begins with it, then those with the typed words in their names, then the others. In each of these, what you
used most stands first, then the order of the file: put what people mean most often at the top.

A word that begins another one of the same entry, such as `heart` next to `hearts`, finds nothing more and only takes
space.

## The emoji

`assets/plugins/emoji` is such a list and the example for all of this. `scripts/make-emoji.py` makes it from Unicode's
emoji and the names that CLDR has for them. It comes in English and Turkish; for another language run the script with
its code and build:

```bash
python3 -I scripts/make-emoji.py en tr de
```
