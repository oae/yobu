# Yobu themes: the specification

Version 1 of the format. This is everything a program needs to read, show and write Yobu's themes the way Yobu does. The
code is `pkg/base/theme*.blood`; [theme.schema.json](theme.schema.json) is the schema for editors, and
[the guide](THEMES.md) shows how to make a theme. A test keeps the tables of names, the constants, the schema and the
test vectors here equal to the code.

A theme is one JSON file. It names two colours for a dark side, a light side or both: the ground of the shelf and the
accent. All other colours are worked out from those two, and any of them can be set by the file instead.

```json
{
  "yobu": 1,
  "name": "Blood",
  "by": "Yobu",
  "motion": "blood",
  "dark": {
    "canvas": "#0a0304",
    "accent": "#ff2a30",
    "colors": { "text": "#ff706a" },
    "code": { "string": "#ff9c8c" }
  },
  "light": { "canvas": "#fbf3f2", "accent": "#c4121c" }
}
```

## 1. The file

A file is UTF-8 text of at most 262144 bytes. It is JSON (RFC 8259) with three things more:

- a byte order mark at the start is skipped;
- comments, `// to the end of the line` and `/* closed */`, may stand wherever a space may;
- one comma may stand before a closing `}` or `]`, if there is a value before it.

Names are compared after their escapes are read, and capital letters count. An escape for one half of a surrogate pair
without the other is read as U+FFFD. Values nested deeper than 128 levels are refused. A writer writes plain JSON: no
comments, no commas at the end.

### 1.1 At the top

| Key | Needed | Value | Without it |
|---|---|---|---|
| `yobu` | yes | the whole number `1`: the version of the format, and what tells a theme from other JSON | |
| `name` | yes | a name | |
| `by` | no | a name: who made it | nobody is named |
| `motion` | no | one of the motions of section 5 | `plain` |
| `dark` | one of the two | a side | the theme has no dark side |
| `light` | one of the two | a side | the theme has no light side |
| `$schema` | no | anything: it is for editors | |

Any other key at the top is ignored, whatever its value, so that programs can keep notes there. A program that checks
themes should name them. None of the keys in the table may be there twice.

A **name** is text of 1 to 48 characters (Unicode scalar values) after spaces, tabs, line ends and form feeds around it are cut.
At least one of them is not a space of any kind (U+0020, U+00A0, U+1680, U+2000 to U+200A, U+202F, U+205F, U+2800,
U+3000, U+3164) or a joiner.
These may not be in it, because they cannot be seen or make a name look like another one: U+0000 to U+001F, U+007F to
U+009F, U+00AD, U+061C, U+200B, U+200E, U+200F, U+2028 to U+202E, U+2060 to U+206F and U+FEFF. The two joiners, U+200C
and U+200D, may.

### 1.2 A side

| Key | Needed | Value |
|---|---|---|
| `canvas` | yes | a colour: the ground of the shelf |
| `accent` | yes | a colour: what is chosen, switched on, or a link |
| `colors` | no | an object of colours: the names of section 2 from `card` to `cover` |
| `code` | no | an object of colours: `keyword`, `string`, `number`, `comment` |

Here every other key is an error, because it is a slip of the finger that would otherwise do nothing. No key may be
there twice. `canvas` and `accent` stand beside `colors`, never in it.

The name of a side says when it is used, not what it looks like: whether colours are worked out as for a dark or for a
light ground follows from its canvas alone (section 3.3).

### 1.3 A colour

A string with nothing around the colour, not even a space:

- `#rgb` or `#rrggbb`, in small or capital letters. `#rgb` is `#rrggbb` with every digit twice.
- `oklch(L C H)`, with `oklch` in small or capital letters and spaces (U+0020, no tabs) between the three; there may be
  some inside the brackets too. L is a number from 0 to 1, or
  from 0% to 100%; C is a number from 0 to 1; H is degrees from -360 to 360, without a unit. A number has digits, at
  most one point, and a minus in front if it is negative: no exponent, no plus, at most 24 characters. What no screen
  can show loses chroma as in section 3.2.

The colours of a theme are solid. `#rgba`, `#rrggbbaa` and `oklch(L C H / A)` are errors, also when nothing shines
through. Every colour becomes three whole numbers from 0 to 255 as soon as it is read, and everything after that starts
from those.

## 2. The colours

The first two are always in the file. The others may be set in `colors` or `code`, and are worked out when they are not.
What a file sets is used exactly as written, even when it is hard to read, and what is worked out after it goes by it.

| Name | In | What it paints |
|---|---|---|
| `canvas` | the side | the panel behind everything; what words found in a picture are shown on |
| `accent` | the side | fills: the chosen tab, the ring around the chosen card, switches, sliders, the caret, buttons to go on |
| `card` | `colors` | cards, the search field, the settings window, chips on a picture |
| `well` | `colors` | fields to type in, in the settings |
| `pane` | `colors` | the box that asks a question in the settings |
| `raised` | `colors` | buttons, notes, the ground of a picture, a tab under the pointer |
| `hover` | `colors` | a button under the pointer, the chosen page of the settings |
| `line` | `colors` | borders and lines |
| `text` | `colors` | titles and what was copied |
| `soft` | `colors` | names, second lines, tabs and icons that are not chosen |
| `muted` | `colors` | times, sizes, hints |
| `onAccent` | `colors` | words and icons on `accent` |
| `accentText` | `colors` | the accent where it is words or an icon: kinds, links, found words, keys to press |
| `star` | `colors` | favourites |
| `danger` | `colors` | deleting, errors, what was too large to keep |
| `cover` | `colors` | what covers a secret, and what the motions are made of |
| `keyword` | `code` | words of the language, tags, the keys of JSON |
| `string` | `code` | text in quotes |
| `number` | `code` | numbers, `true`, `null` |
| `comment` | `code` | comments |

Three more colours belong to the cover. They always follow from `cover` and cannot be set: its bright edge
(`coverEdge`), its dark depths (`coverDeep`), and the words and icons on it (`onCover`).

## 3. Working the colours out

All of this is done in 64-bit floating point. A colour is rounded to three whole numbers where this says "the colour
of", and what follows uses the rounded one. The same file gives the same colours in every program; section 8 has numbers
to check one with.

### 3.1 sRGB, contrast, mixing

For a channel `v` from 0 to 255, `c = v / 255`:

- light: `c / 12.92` if `c <= 0.04045`, else `((c + 0.055) / 1.055) ^ 2.4`
- back: `x * 12.92` if `x <= 0.0031308`, else `1.055 * x ^ (1 / 2.4) - 0.055`; then cut to 0..1, times 255, rounded,
  halves up
- luminance: `0.2126 R + 0.7152 G + 0.0722 B` of the light
- contrast of two colours: `(a + 0.05) / (b + 0.05)` of their luminances, the higher one above (WCAG 2)

`mix(a, b, t)` is, for each channel of 0 to 1, `a * (1 - t) + b * t`, times 255 and rounded: in sRGB, as a see-through
`b` over `a` would be drawn.

`ink(c)`, what stands on `c`: of `#171313` and `#fffaf8` the one with more contrast with `c`. If that is less than 4.5,
of `#000000` and `#ffffff` the one with more. The light one, when both have the same.

### 3.2 OKLCH

From light R, G, B to OKLab, with ∛ the cube root:

```
l = ∛(0.4122214708 R + 0.5363325363 G + 0.0514459929 B)
m = ∛(0.2119034982 R + 0.6806995451 G + 0.1073969566 B)
s = ∛(0.0883024619 R + 0.2817188376 G + 0.6299787005 B)
L = 0.2104542553 l + 0.7936177850 m - 0.0040720468 s
a = 1.9779984951 l - 2.4285922050 m + 0.4505937099 s
b = 0.0259040371 l + 0.7827717662 m - 0.8086757660 s
```

`C = hypot(a, b)`, and the hue is `atan2(b, a)` in degrees; `a = C cos h`, `b = C sin h`. Back again:

```
l = (L + 0.3963377774 a + 0.2158037573 b)³
m = (L - 0.1055613458 a - 0.0638541728 b)³
s = (L - 0.0894841775 a - 1.2914855480 b)³
R =  4.0767416621 l - 3.3077115913 m + 0.2309699292 s
G = -1.2684380046 l + 2.6097574011 m - 0.3413193965 s
B = -0.0041960863 l - 0.7034186147 m + 1.7076147010 s
```

**The colour of (L, C, h).** A screen shows it when R, G and B are all between -0.0001 and 1.0001. If they are not, C
becomes smaller, and L and h stay: start with `low = 0`, `high = C`, and as long as `high - low > 0.000001` take the
middle; if it can be shown it is the new `low`, else the new `high`. Take `low`. Then go to sRGB as in 3.1.

**Readable.** `readable(x, on, least, way)` is the colour of `x = (L, C, h)`, only as much lighter or darker as it needs
to have a contrast of `least` with every colour in the list `on`:

1. If the colour of `x` has it, that is the answer.
2. Otherwise halve 18 times. Lighter: `low = L`, `high = 1`; a middle that has the contrast is the new `high`, else the
   new `low`; take `high` at the end. Darker: `low = 0`, `high = L`; a middle that has it is the new `low`, else the new
   `high`; take `low`. C and h stay as they are, and each middle is judged by its rounded colour.
3. If the colour that was taken does not have the contrast, the answer is `#ffffff` (lighter) or `#000000` (darker).
   That may not have it either: then nothing has.

### 3.3 The steps, in this order

A colour that the file sets is not worked out, and stands in for the worked-out one in every later step.

**0. The start.** The side is worked out as dark if the luminance of the canvas is below 0.179, else as light. `ground`
and `accent` are canvas and accent in OKLCH. `base` is the L of `ground`, but at least 0.12 and at most 0.975. `tint` is
`accent` with a C of at most 0.25. `hue` is `accent`, or `ground` if the C of `accent` is below 0.02: a grey has no hue
to give. "Outwards" is lighter on a dark side and darker on a light one.

**1. Surfaces.** Each has a step in lightness and a share of the accent:

| Name | Dark step | Dark share | Light step | Light share |
|---|---|---|---|---|
| `card` | 0.038 | 0.1 | 0.025 | 0 |
| `well` | -0.018 | 0 | -0.012 | 0.03 |
| `pane` | 0.021 | 0.05 | 0.012 | 0 |
| `raised` | 0.085 | 0.2 | -0.045 | 0.07 |
| `hover` | 0.15 | 0.4 | -0.095 | 0.14 |
| `line` | 0.21 | 0.35 | -0.17 | 0.2 |

`L = base + step`, cut to 0..1; `a` and `b` are those of `ground` plus the share times those of `tint`. The colour is
`readable(x, [#ffffff], 4.5, darker)` on a dark side and `readable(x, [#000000], 4.5, lighter)` on a light one, so that
white, or black, can always be read on it.

**2. Words.** `x` has the hue of `hue`, and a C of the given share of its C, but not more than the most:

| Name | L dark | L light | Share | Most |
|---|---|---|---|---|
| `text` | 0.913 | 0.23 | 0.25 | 0.035 |
| `soft` | 0.824 | 0.4 | 0.6 | 0.05 |
| `muted` | 0.74 | 0.5 | 0.55 | 0.04 |

- `text`: first `t = readable(x, [canvas, card], 7, outwards)`, then `readable(t in OKLCH, its grounds, 4.5, outwards)`.
- `soft`, then `muted`: `readable(x, its grounds, 4.5, outwards)`. The grounds are in section 4.

**3. `onAccent`** is `ink(accent)`.

**4. `accentText`** is `readable(accent, its grounds, 4.5, outwards)`: the accent itself wherever that can be read.

**5. `star`** is `readable(x, its grounds, 4.5, outwards)` with L 0.82 (dark) or 0.55 (light), the C of `hue` but at least
0.07 and at most 0.15, and the hue 50 degrees further on; 85 degrees if the C of `hue` is below 0.02, too.

**6. `danger`** has C 0.16 and hue 25 on a dark side, C 0.2 and hue 27 on a light one. It is seen on a little of itself,
so it is worked out in rounds. Start with the colour of L 0.74 (dark) or 0.52 (light). A round is
`readable(x, its grounds, 4.5, outwards)`, where `x` has the L of the colour so far and the grounds are mixed with the
colour so far. Stop when a round changes nothing, and after 8 rounds.

**7. `cover`** is the colour of the accent with its L less 0.15, but at least 0.38 and at most 0.55. Then, with
`(L, C, h)` that of the cover, whether set or worked out:

- `onCover` is `ink(cover)`.
- `coverDeep` is `readable((0.76 L, 0.76 C, h), [onCover], 4.5, way)`, lighter if `onCover` has a luminance below 0.179,
  else darker.
- `coverEdge` is the colour of `(L + 0.3 but at most 0.96, 0.68 C, h)`.

**8. Code.** `keyword` is `accentText`. `string` is `readable(x, [card], 4.5, outwards)` with L 0.824 (dark) or 0.42
(light), 0.6 of the C of `hue` but at most 0.12, and its hue. `number` is `star`. `comment` is `muted`.

## 4. What can be read

Words and icons need a contrast of 4.5 with everything they are seen on:

| Name | Is seen on |
|---|---|
| `text` | `canvas`, `card`, `well`, `pane`, `raised`, `hover` |
| `soft` | `canvas`, `card`, `raised`, `hover` |
| `muted` | `canvas`, `card`, `well`, `pane`, `raised` |
| `onAccent` | `accent` |
| `accentText` | `canvas`, `card`, `raised`, `hover`, `mix(card, accent, 0.16)`, `mix(raised, accent, 0.17)` |
| `danger` | `card`, `pane`, `mix(card, danger, 0.24)`, `mix(pane, danger, 0.24)` |
| `star` | `card`, `mix(card, accent, 0.16)` |
| `keyword`, `string`, `number`, `comment` | `card` |

`accent` itself needs 3 with `canvas` and `card`, to be seen as a fill and as a line.

Two grounds are chosen so that words on them can be read wherever they can on the plain colour:

- A button filled with `accent` is `mix(accent, text, 0.25)` under the pointer. If `onAccent` has less than 4.5 on that,
  it is the accent with 0.25 of `#ffffff` or `#000000`, the one that `onAccent` is further from.
- What is behind the shelf shines through its `canvas`. The canvas is drawn with 78 % on a dark side and 90 % on a light
  one, or with so many whole percent more that `text` and `soft` have 4.5 on it and `muted`, which only the hint of the
  empty shelf has there, 4: over a white wallpaper, if they are lighter than the canvas, and over a black one, if they
  are darker.

What is worked out keeps to this wherever it is possible. It is not always: on a canvas of middle lightness, white and
black are both only just readable, and on the mixtures of the table not even they may be. Then the colour ends at white
or black. A program that checks themes should name every pair that has less than it needs, with the contrast it has. A
program that shows them shows them all the same: a theme is never refused for its colours.

This section is about themes. Colours that a program has from somewhere else, as Yobu has those that Caelestia makes
from the wallpaper, are drawn just as they are: 78 % of the canvas on both sides, and nothing of 4.1.

### 4.1 Themes can't hide warnings

What warns or asks is read in every theme, wherever it comes from. If one of the pairs in a line of this table has less
than it needs, the colours of the theme `yobu` are used for that line, words and grounds alike, and nowhere else: those of
its dark side if the canvas of the worn side is dark (3.3), else those of its light side.

| What | Its pairs | Needs |
|---|---|---|
| warnings | `danger` on `card` and on `mix(card, danger, 0.14)` | 4.5 |
| what could not be kept | `danger`, `text` and `muted` on `card` | 4.5 |
| questions | `text` and `muted` on `pane`, `danger` on `mix(pane, danger, 0.12)` and `mix(pane, danger, 0.24)`, `text` on `raised` and `hover`, `onAccent` on `accent` and on the lit accent | 4.5 |
| questions on cards | `text` on `card`, `raised` and `hover`, `onAccent` on `accent` and on the lit accent | 4.5 |
| covered clips | `text` on `card` | 4.5 |
| notes | `text` on `raised`, `accentText` on `mix(raised, accent, 0.17)` | 4.5 |
| why something is off | `text` and `muted` on `canvas` | 4.5 |
| buttons that delete | `danger` on `card`, `mix(card, danger, 0.16)`, `raised` and `hover` | 3 |
| the way to the themes | `soft` on `canvas`, `card` and `raised`, `text` on `raised`, `accentText` on `hover` | 3 |
| the names of the themes | `text` on `card` | 3 |

The buttons that delete are the bin on a card and on a theme, and those for what was read in pictures. Most do it at
once, so nobody may click one without seeing it; `Undo` on a deleted theme counts as a question on a card. The way to the
themes is the button for the settings and the name of the page Themes in them, under the pointer too. With the names on
that page it has to be seen, so that a theme whose words have the colour of their ground can be left again. A program that
checks themes should name the lines that are not shown in the theme's own colours.

## 5. Motions

`motion` says what the animations of the shelf are made of. Their colours are `cover` and the three that follow from it.

| Name | Made of |
|---|---|
| `plain` | nothing: things fade and slide |
| `blood` | something thick that runs down and hangs on |
| `water` | a tide with waves and foam |
| `fire` | a glowing seam, sparks and ash |
| `leaves` | leaves that unfold and drift |
| `ink` | ink that blooms in water |
| `bubbles` | bubbles that meet and pop |

Any theme may name any of them. How they move is up to the program; one that has none of them shows `plain`. An unknown
name is an error. The user may choose another motion than the theme's (section 7).

## 6. Errors

A theme with one error is not used at all, and the first error is what is said. It comes with the number of its line,
counted from 1 by line feeds, where it has one. Messages repeat at most the first 32 characters of anything in the file,
with characters that cannot be seen as spaces. As they may repeat words of a copied text, they are shown to the user and
never written to a log.

In this order:

1. The size; a comment that is never closed; a file that does not start with `{`; JSON that is not valid.
2. What kind of file it is. With `yobu` it is one of ours. Else, with `version` and `appearance`, one of T3 Code. Else,
   with a list `tokenColors`, or `colors` with a point in one of its names, one of VS Code. Else it is no theme.
3. `yobu` that is not a whole number from 1; `yobu` above 1 ("needs a newer Yobu").
4. A key of section 1.1 that is there twice; `name`; `by`; `motion`; then `dark` and after it `light`: an unknown key, a
   missing `canvas` or `accent`, those two, `colors`, `code`; neither `dark` nor `light`.

For an unknown name in a side, `colors` or `code` the message says where the name belongs, if it belongs somewhere else;
or the nearest right one, if it is at most 3 slips away (a letter wrong, missing, too many, or two in the wrong order,
capitals aside) and not more than half of it; or lists the right ones.

## 7. Files, names and choosing

### 7.1 The folder

The user's own themes are in `$XDG_CONFIG_HOME/yobu/themes` (`~/.config/yobu/themes`), one a file, called `ID.json`. The
id is the name of the file; the `name` in the file is what is shown. They need not fit together.

- An id is 1 to 48 small letters `a` to `z`, digits and hyphens. It may not be that of a built-in theme or `wallpaper`.
- Files whose name starts with a point are left out, and so is everything that does not end in `.json`. The first 100 by
  name are read. A link is followed; what is not a regular file is not read.
- A file that is no theme is left out and named, with the reason. The others are not affected.
- Themes are listed with the built-in ones first (`yobu`, `blood`, `ocean`, `ember`, `grove`, `iris`, `t3-chat`), then
  the user's own by name, capitals aside.
- A file that is changed or put there by hand counts at once.
- Two themes have **the same name** when 7.2 makes the same id of the names in their files: `Sea`, `sea!` and `Séa` are
  one name. What the files are called does not matter for this.
- Whoever names a theme, in the settings or in a command, may give its id or its name. The id goes first, taken as it
  is; else it is the first theme in the list with this name. A program that deletes or changes something for a name asks
  for the id when several have it. The file with the id being broken means that there is no such theme.

### 7.2 From a name to an id

Go through the characters of the name, cut as in 1.1:

- `A` to `Z` become small; `a` to `z` and digits stay.
- U+00C0 to U+017F become the letter they are made from. This is all of them, 192 in order; the two hyphens in it are ×
  and ÷, which are no letters and count as everything else:

```
aaaaaaaceeeeiiiidnooooo-ouuuuytsaaaaaaaceeeeiiiidnooooo-ouuuuyty
aaaaaaccccccccddddeeeeeeeeeegggggggghhhhiiiiiiiiiiiijjkkklllllll
lllnnnnnnnnnoooooooorrrrrrssssssssttttttuuuuuuuuuuuuwwyyyzzzzzzs
```

- U+0300 to U+036F, marks that stand on the letter before them, are dropped.
- Everything else is one hyphen, but none at the start and never two in a row. If it is above U+007F, something is
  **lost**.

A hyphen at the end is cut. If nothing is lost and there are 1 to 48 characters, that is the id. Otherwise it is the
first 39 of them (or `theme` if there are none), without a hyphen at the end, then a hyphen and the 32-bit FNV-1a of the
name, cut as in 1.1 and in UTF-8, as 8 small hexadecimal digits: two such names do not meet in one file. (Start with
`0x811c9dc5`; for each byte, xor it in and multiply by `0x01000193`, modulo 2^32.) `T3 Chat` is `t3-chat`, `Grün & Blau`
is `grun-blau`, `海` is `theme-ff1f4d09`.

### 7.3 Adding a theme

What is written is always this format, tidy: two spaces for each level, the keys in the order of the tables, colours as
`#rrggbb`, only what the theme itself sets, and `motion` only when it is not `plain`.

1. For n = 1, 2, 3 ... take the name with ` n` behind it (nothing for 1; the name is cut so that both have 48
   characters). If a theme with the same name (7.1) is equal to the new one in everything else, it is there already:
   done. If no theme has the name, stop.
2. If n is above 1 and the plain name is not that of a built-in theme or `wallpaper`, another theme of the user's has
   the name; of several it is the first in the list. Nothing is written before the user is told which one that is and
   says "replace" or "both". Replacing writes the new theme into the file of that one, whatever the file is called and
   whatever numbered copies there are. "Both" goes on with the name with n.
3. Themes that have the name of a built-in one get their number without a question. Built-in themes are never replaced.
4. The new file is called after the id of the name. If that is reserved, or there is such a file, also a broken one, it
   gets `-2`, `-3` ... behind it, cut like a name. No file is ever written over but the one of step 2.
5. A 101st file is refused.

### 7.4 Which one is worn

`config.toml`:

| Key | Values | Without it |
|---|---|---|
| `theme_source` | `auto`, `theme`, `builtin`; `caelestia` is the same as `auto` | `auto` |
| `[theme] light` | the id or the name of a theme | `yobu` |
| `[theme] dark` | the id or the name of a theme | `yobu` |
| `[theme] mode` | `desktop`, `light`, `dark` | `dark`, as it was before there were themes; the file of a new installation says `desktop` |
| `[theme] motion` | `theme`, or a motion of section 5 | `theme` |

1. With `auto`, if Caelestia has made colours from the wallpaper (`$XDG_STATE_HOME/caelestia/scheme.json` has an object
   `colours`), those are worn, with `plain`, or the motion of the settings.
2. Otherwise the side is that of `mode`. `desktop` is what the desktop portal says (`org.freedesktop.appearance`,
   `color-scheme`: 1 is dark, 2 is light); if it says nothing, the `mode` in Caelestia's file; if there is none, dark.
3. The theme is the one of `[theme]` for this side, or Yobu's own with `builtin`. If it is gone, broken or does not have
   this side, Yobu's own stands in for it.
4. The motion is that of the settings, or with `theme` that of the worn theme.

Choosing a theme sets it for every side it has and leaves the other side as it is. A theme with both sides may be chosen
for one of them only.

From Caelestia's file: `canvas` is `background`, `accent` and `accentText` and `keyword` are `primary`, `card` is
`surfaceContainer`, `well` is `surfaceContainerLowest`, `pane` is `surfaceContainerLow`, `raised` is
`surfaceContainerHighest`, `hover` is `secondaryContainer`, `line` is `outlineVariant`, `text` is `onSurface`, `soft`
and `string` are `secondary`, `muted` and `comment` are `onSurfaceVariant`, `onAccent` is `onPrimary`, `star` and
`number` are `tertiary`, `danger` is `error`. One that is missing is that of Yobu's dark side. The cover is worked out
as in step 7.

## 8. Test vectors

OKLCH, to six and three digits:

| Colour | L | C | h |
|---|---|---|---|
| `#ff0000` | 0.627955 | 0.257683 | 29.234 |
| `#00ff00` | 0.866440 | 0.294827 | 142.495 |
| `#0000ff` | 0.452014 | 0.313214 | -95.948 |
| `#a5c9d4` | 0.813275 | 0.041352 | -141.719 |
| `#0b1014` | 0.169639 | 0.011537 | -117.471 |

A side in, all its colours out. `surfaces` are `card`, `well`, `pane`, `raised`, `hover`, `line`; `words` are `text`,
`soft`, `muted`, `onAccent`, `accentText`, `star`, `danger`; `cover` is `cover`, `coverEdge`, `coverDeep`, `onCover`;
`code` is `keyword`, `string`, `number`, `comment`. A name in the first line that is neither `canvas` nor `accent` is a
colour that the side sets itself.

```
canvas=#0b1014 accent=#a5c9d4
  surfaces #11191e #070c10 #0e1519 #19242b #24363e #34454d
  words    #dbe4e7 #b4cad0 #9cafb4 #171313 #a5c9d4 #b1c3f3 #ff7e77
  cover    #567882 #bad3da #395158 #fffaf8
  code     #a5c9d4 #b4cad0 #b1c3f3 #9cafb4
canvas=#e7eef1 accent=#2a6b7e
  surfaces #eff6f9 #e2eaee #ebf2f5 #d5e0e4 #c1d1d6 #a7b9c0
  words    #131f23 #2c4d58 #496772 #fffaf8 #185c6f #53608c #a3000e
  cover    #004a5c #789fad #00303d #fffaf8
  code     #185c6f #31535d #53608c #496772
canvas=#0a0304 accent=#ff2a30
  surfaces #1c0506 #080203 #140506 #2f0609 #4f0009 #5f181a
  words    #f9dad6 #e4bab4 #c3a29e #171313 #ff4d47 #fbb540 #ff7e77
  cover    #b80015 #ff9c92 #7e000b #fffaf8
  code     #ff4d47 #ffada3 #fbb540 #c3a29e
canvas=#fbf3f2 accent=#c4121c
  surfaces #fffdfd #fbeeec #fff7f6 #f5e1de #eecdc9 #dcb2ad
  words    #2b1614 #603d39 #795b57 #fffaf8 #ae0012 #855a00 #ac0010
  cover    #81000a #d17e75 #570004 #fffaf8
  code     #ae0012 #822c27 #855a00 #795b57
canvas=#17212b accent=#70b9ee
  surfaces #1b2b39 #131d27 #192633 #20374b #244967 #385a76
  words    #d4e5f3 #aacae3 #95afc2 #171313 #77c1f6 #c4b9ff #ffa098
  cover    #2d78aa #a4d4fa #1c5175 #fffaf8
  code     #77c1f6 #a1cbec #c4b9ff #95afc2
canvas=#f3f7f4 accent=#1b7d50
  surfaces #fcfffd #edf4ef #f7fbf8 #e0eae3 #ccdbd1 #b0c4b7
  words    #112118 #2f503d #506a5b #fffaf8 #00683f #00727f #ad0010
  cover    #00502f #79a48a #00351d #fffaf8
  code     #00683f #29583f #00727f #506a5b
canvas=#1f1a24 accent=#db2777
  surfaces #311e2d #1b1620 #281d29 #462438 #682748 #763b59
  words    #f7d9e1 #e2b9c4 #c1a1a9 #ffffff #ff80aa #ffaf80 #ff978f
  cover    #99004e #ea8aa7 #680033 #fffaf8
  code     #ff80aa #ffa8c2 #ffaf80 #c1a1a9
canvas=#000000 accent=#ffffff
  surfaces #0d0d0d #030303 #090909 #171717 #262626 #353535
  words    #e2e2e2 #c5c5c5 #ababab #171313 #ffffff #d9c190 #ff7e77
  cover    #717171 #cdcdcd #4c4c4c #fffaf8
  code     #ffffff #c5c5c5 #d9c190 #ababab
canvas=#ffffff accent=#000000
  surfaces #ffffff #f3f3f3 #fbfbfb #e8e8e8 #d7d7d7 #bfbfbf
  words    #1d1d1d #484848 #636363 #fffaf8 #000000 #705a2c #ae0010
  cover    #424242 #989898 #2b2b2b #fffaf8
  code     #000000 #4d4d4d #705a2c #636363
canvas=#202020 accent=#808080
  surfaces #292929 #1c1c1c #252525 #353535 #464646 #565656
  words    #e2e2e2 #c5c5c5 #ababab #171313 #b3b3b3 #d9c190 #ffa29a
  cover    #555555 #aeaeae #383838 #fffaf8
  code     #b3b3b3 #c5c5c5 #d9c190 #ababab
canvas=#ffffff accent=#ffff00
  surfaces #ffffff #f3f3ee #fbfbfb #e8e9de #d8dac4 #c1c2a3
  words    #1e1e0a #494a2a #64654b #171313 #626200 #008657 #ae0010
  cover    #777700 #d1d395 #505000 #fffaf8
  code     #626200 #515100 #008657 #64654b
canvas=#000080 accent=#000090
  surfaces #00178b #000d6b #00048c #001fa8 #002ad2 #0740ec
  words    #d7e3fa #b5c6e7 #9eabc5 #fffaf8 #90b5ff #e3aaff #ff8880
  cover    #042cac #6c95ee #021b76 #fffaf8
  code     #90b5ff #a9c5ff #e3aaff #9eabc5
canvas=#757575 accent=#00ff00
  surfaces #6e7a6c #707070 #727872 #657d62 #4f824b #558151
  words    #ffffff #fffffe #fffffe #171313 #ffffff #ffffff #ffffff
  cover    #008a00 #9ce395 #368431 #000000
  code     #ffffff #fffffe #ffffff #fffffe
canvas=#767676 accent=#00ff00
  surfaces #7d7d7d #727671 #7a7a7a #6e776d #677966 #627b60
  words    #000000 #000000 #000100 #171313 #000000 #001616 #000000
  cover    #008a00 #9ce395 #368431 #000000
  code     #000000 #001800 #001616 #000100
canvas=#0a0304 accent=#ff2a30 card=#180609 raised=#2c0a10 text=#ff706a cover=#a8121d string=#ff9c8c
  surfaces #180609 #080203 #140506 #2c0a10 #4f0009 #5f181a
  words    #ff706a #e4bab4 #c3a29e #171313 #ff4d47 #fbb540 #ff7e77
  cover    #a8121d #f8938b #730911 #fffaf8
  code     #ff4d47 #ff9c8c #fbb540 #c3a29e
canvas=#ffffff accent=#2a6b7e card=#203040 star=#ffd700
  surfaces #203040 #f1f3f4 #fbfbfb #e4e9ea #d1d9dc #b6c2c6
  words    #000000 #000000 #000000 #fffaf8 #000000 #ffd700 #000000
  cover    #004a5c #789fad #00303d #fffaf8
  code     #000000 #000000 #ffd700 #000000
```

These were worked out by a second program that was written from this text, not with Yobu's code.

## 9. Themes of other programs

They are turned into this format when they are read, and stored as this format. Only what is listed here is taken over.
Surfaces are always worked out. A colour other than canvas and accent is taken over only if it has a contrast of 4.5
with all it is seen on (section 4), given what was taken before it, and differs from what would be worked out. A colour of
code and `star` that have less first become `readable(x, its grounds, 4.5, outwards)`, so that they keep their hue.

Colours are read as in 1.3, and `#rgba`, `#rrggbbaa` and `oklch(L C H / A)` as well: a see-through one is mixed into the
canvas, a see-through canvas into the default of its side. Other ways to write a colour, such as `rgb()` and `var()`,
are not read: for canvas and accent that is an error in a theme of T3 Code, and otherwise the colour is left out. Of a
key that is there twice, the last one counts.

The name is cut to 48 characters and loses those that may not be in one. If it is one word, `-`, `_` and `.` become
spaces and each part gets a capital: `one-dark` is `One Dark`.

### 9.1 T3 Code

A file with `version`, whatever it is, and `appearance`, which has to be `dark` or `light`: the side of its `colors`,
which it needs; `variants` may have the colours of the other one. Its `css`, `id`, `collection` and font styles are left
out.

| Ours | Theirs |
|---|---|
| `name` | `name`, else `T3 Code theme` |
| `canvas` | `canvas` in the colours of the side, else for the first side at the top, else `#1f1a24` (dark) or `#fdf7fd` (light) |
| `accent` | `accent`, in the same places, else `#db2777`; `focus` of the side instead, if the accent has less than 3 on the canvas and `focus` does not |
| `text` | `text` |
| `muted` | `textMuted` |
| `onAccent` | `accentForeground` |
| `star` | `messageAction` |
| `danger` | `errorForeground` |
| `keyword`, `string`, `number`, `comment` | `color` of the same name in `syntax`, under the side |

In this order. `motion` is `plain`.

### 9.2 VS Code

A file with a list `tokenColors`, or with `colors` that have a point in one of their names. It becomes a theme with one
side: `type` says which (`dark`, `hc-black`; `light`, `hc-light`), else the canvas, as in step 0.

| Ours | Theirs |
|---|---|
| `name` | `displayName`, else `name`, else `VS Code theme` |
| `canvas` | `editor.background`, needed; its transparency is ignored |
| `accent` | the first with a contrast of 3 on the canvas of `focusBorder`, `button.background`, `textLink.foreground`, `activityBarBadge.background`, `progressBar.background`, `badge.background`; else the one of them with the most; that of Yobu's own theme if there is none or it has less than 1.1 |
| `text` | `editor.foreground`, else `foreground` |
| `muted` | `descriptionForeground` |
| `danger` | `editorError.foreground`, else `errorForeground` |
| `keyword` | the rule for `keyword.control`, else `keyword`, else `storage` |
| `string` | the rule for `string.quoted` |
| `number` | the rule for `constant.numeric` |
| `comment` | the rule for `comment` |

"Else" also means that the one before could not be read. In this order. A rule of `tokenColors` counts for a scope if
one of its own (a string with commas, or a list of them) is that scope or its beginning up to a point: `keyword` counts
for `keyword.control`. The longest wins, and of equally long ones the last. Its `settings.foreground` is the colour. A
rule without a scope is left out.

## 10. Versions

`yobu` goes up when a reader of the version before would refuse a new theme or show it wrongly: for a new name in a
side, in `colors` or `code`, for a new motion, for a new way to write a colour, or when the same file would give other
colours. A new key at the top that may be ignored does not need a new version.

A reader refuses a theme with a higher version than it knows and says that a newer Yobu is needed; it does not guess. It
reads all lower ones, and a file that names a lower version keeps the meaning and the colours it had. A writer names the
lowest version that has everything the theme uses.
