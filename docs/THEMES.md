# Themes for Yobu

A theme changes the colours of Yobu: of the shelf, the list beside the mouse, the launcher and the settings window. You need two colours to make one: the ground, and
the colour of what is chosen. Yobu works out all the others, so that everything can be read.

You do not have to know anything about programming. A theme is a small text file, and this guide shows every step.

![The seven themes of Yobu, dark on the left and light on the right](../assets/themes.webp)

- [Use a theme](#use-a-theme)
- [Make your first theme](#make-your-first-theme)
- [Change single colours](#change-single-colours)
- [Light and dark](#light-and-dark)
- [The colours of code](#the-colours-of-code)
- [Motion](#motion)
- [Can everything be read?](#can-everything-be-read)
- [Give a theme to somebody else](#give-a-theme-to-somebody-else)
- [Bring one over from T3 Code or VS Code](#bring-one-over-from-t3-code-or-vs-code)
- [The command line](#the-command-line)
- [Three examples, from start to end](#three-examples-from-start-to-end)
- [Let an AI assistant write one](#let-an-ai-assistant-write-one)
- [What the messages mean](#what-the-messages-mean)

All rules and numbers, for people who write programs, are in [the specification](THEME-SPEC.md).

## Use a theme

Open the settings with the button on the shelf, or with `yobu settings`, and go to **Themes**.

![The page Themes in the settings](../assets/theme-page.webp)

- **Click a picture** to use that theme. The shelf changes at once.
- **The sun and the moon** under a picture use the theme only for light or only for dark. So you can have Ember by day
  and Ocean by night. A theme without a sun has no light side.
- **Light or dark** at the top says which side you see. **Follow the desktop** changes together with the rest of your
  desktop.
- **Wallpaper** is the first picture if you use Caelestia. It takes the colours that Caelestia makes from your
  wallpaper, and changes with it.

### Use a theme that you copied

Copy the text of a theme anywhere: from a web page, a chat, a file. The shelf knows what it is and shows the theme on
its card. Click **Use this theme**, or choose the card and press Ctrl+Enter.

![The card of a copied theme, and the shelf after "Use this theme"](../assets/theme-card.webp)

In the settings you can do the same: copy the theme, go to the page Themes, and click **Paste theme** or press Ctrl+V.

If you already have another theme with the same name, Yobu says which one and asks. **Replace** puts the new one in the
place of the old one. **Keep both** gives the new one a number, like "Sea 2". Nothing is lost without a question.
What counts is the `"name"` in the file, not what the file is called. "Sea" and "sea!" are the same name: capitals,
accents and signs make no difference.

### Delete a theme

Point at the picture of one of your own themes and click the bin, or choose it with the keys and press Delete. For five
seconds you can take it back with **Undo** or Ctrl+Z. The themes that come with Yobu cannot be deleted.

If you delete the theme that you use, the shelf goes back to Yobu's own colours.

## Make your first theme

Copy this text:

```json
{
  "yobu": 1,
  "name": "Midnight Lemon",
  "dark": {
    "canvas": "#15151f",
    "accent": "#ffd24a"
  }
}
```

Open the shelf and click **Use this theme**. That is all. This is what you get from two colours:

![The shelf in Midnight Lemon](../assets/theme-lemon.webp)

What the lines mean:

| Line | What it says |
|---|---|
| `"yobu": 1` | This is a theme for Yobu. Always write it like this. |
| `"name"` | What the theme is called. 1 to 48 characters, in any language. |
| `"dark"` | The colours for a dark desktop. `"light"` is for a light one. You need at least one of them. |
| `"canvas"` | The ground: the colour of the shelf behind the cards. |
| `"accent"` | The colour of what is chosen: the tab, the ring around a card, switches, buttons. |

You may also say who made it, with `"by": "Your name"`, and how it [moves](#motion).

### Change it and watch

Yobu keeps your themes in a folder, one file for each: `~/.config/yobu/themes`. The theme above is the file
`midnight-lemon.json` there. Open it in any text editor, open the shelf or the settings next to it, change a colour and
save. The shelf changes as soon as you save.

You can also put a new file there yourself. It may be called anything with small letters, digits and hyphens, and ends in
`.json`.

If you make a mistake, nothing breaks. The shelf shows Yobu's own colours until the file is right again, and the page
Themes says what is wrong and in which line.

### How to write a colour

- `"#ffd24a"`: six digits, two each for red, green and blue. This is what almost every program gives you.
- `"#fd4"`: the short way for `"#ffdd44"`.
- `"oklch(0.88 0.15 90)"`: lightness from 0 to 1, how colourful it is from 0 to about 0.3, and the hue in degrees. This
  way is good for changing a colour a little: a larger first number makes it lighter and keeps the hue.

Colours cannot be see-through. The shelf itself lets a little of your wallpaper through, so the ground may look a bit
different there than in your editor. It lets less through when the words on it would be hard to read over a white or a
black wallpaper.

To take a colour from your screen, run `hyprpicker -a` and click on it. Yobu keeps the copied colour on a card.

### Two colours that go well together

- For a dark theme take a very dark ground, not pure black: `#15151f`, `#101d29`, `#1f1a14`. A little of a hue in it
  makes the whole shelf warmer or cooler.
- For a light theme take a very light ground: `#f4ecd8`, `#f6f8f3`.
- The accent should stand out from the ground. Bright on dark, strong on light.
- Avoid a ground in the middle, like `#777777`. Neither black nor white can be read well on it.

### Notes in the file

You can write notes with `//`. A comma too many at the end of a list does no harm.

```json
{
  "yobu": 1,
  "name": "Midnight Lemon",
  // My wallpaper has the same blue.
  "dark": {
    "canvas": "#15151f",
    "accent": "#ffd24a", // the lemon
  },
}
```

The notes stay in the file as long as you edit it yourself. When you copy or add a theme, Yobu writes it anew without
them.

If your editor can help with JSON files, add this line and it suggests every name while you type:

```json
{
  "$schema": "https://raw.githubusercontent.com/oae/yobu/main/docs/theme.schema.json",
  "yobu": 1,
  "name": "Midnight Lemon",
  "dark": {
    "canvas": "#15151f",
    "accent": "#ffd24a"
  }
}
```

## Change single colours

Yobu works out 17 more colours from your two. If you do not like one of them, set it yourself. Put it into `"colors"`:

```json
{
  "yobu": 1,
  "name": "Midnight Lemon",
  "dark": {
    "canvas": "#15151f",
    "accent": "#ffd24a",
    "colors": {
      "text": "#fff6dc",
      "star": "#ff8fa3"
    }
  }
}
```

Here the words became warmer and the star pink. All other colours are still worked out, and they fit to the ones that
you set. A colour that you set is used exactly as you wrote it.

This is what each name paints:

![The shelf, with names of colours pointing at what they paint](../assets/theme-colors.webp)

![The settings, with the names of the colours that are seen best there](../assets/theme-colors-settings.webp)

| Name | What it paints |
|---|---|
| `card` | cards, the search field, the settings window |
| `well` | fields in the settings that you can type in |
| `pane` | the box that asks a question in the settings |
| `raised` | buttons, short notes, a tab under the pointer |
| `hover` | a button under the pointer, the chosen page of the settings |
| `line` | borders and lines |
| `text` | what you copied, titles |
| `soft` | names, tabs and icons that are not chosen |
| `muted` | times, sizes, hints |
| `onAccent` | words and icons on the accent |
| `accentText` | the accent where it is a word or an icon: links, found words, the kind of a card |
| `star` | favourites |
| `danger` | deleting, errors, what was too large to keep |

`canvas` and `accent` stand beside `"colors"`, not in it.

Good to know:

- **Start with few.** `text`, `star` and `accentText` change the most. Leave the surfaces (`card`, `raised`, `hover` and
  so on) alone until the rest is right.
- **`accent` and `accentText` are two things.** `accent` fills a tab. `accentText` is the same colour as a word. A dark
  blue is a fine tab but a bad word on a dark card, so Yobu makes the word lighter. You only need `accentText` if you
  want something else.
- **To see how it is done, copy one of ours.** Point at its picture and click the two sheets, or run
  `yobu theme show blood`.

## Light and dark

A theme can have two sides. Your desktop is dark in the evening and light by day, and the shelf changes with it:

```json
{
  "yobu": 1,
  "name": "Moss",
  "dark": {
    "canvas": "#161b17",
    "accent": "#7fb069"
  },
  "light": {
    "canvas": "#f6f8f3",
    "accent": "#3f7a2e"
  }
}
```

- The accent of the light side should be darker than that of the dark side. Bright green shines on black, but it is hard
  to see on white.
- `"colors"` and `"code"` belong to one side. Write them once in each side that needs them.
- A theme with one side is fine too. Then you choose another theme for the other side.
- The names say when a side is used, not how it has to look. A "light" side with a dark ground is allowed.

Which side you see is up to **Light or dark** on the page Themes. With **Follow the desktop** Yobu asks your desktop. If
your desktop does not say, you see the dark side.

## The colours of code

Copied code has four colours of its own. They go into `"code"`:

```json
{
  "yobu": 1,
  "name": "Night Harbor",
  "dark": {
    "canvas": "#101d29",
    "accent": "#4fb3d9",
    "code": {
      "keyword": "#c792ea",
      "string": "#a5e075",
      "number": "#f78c6c",
      "comment": "#748f9e"
    }
  }
}
```

| Name | What it paints | If you leave it out |
|---|---|---|
| `keyword` | words like `if` and `return`, tags, the names in JSON | like `accentText` |
| `string` | text in quotes | a soft shade of the accent |
| `number` | numbers, `true`, `null` | like `star` |
| `comment` | notes in the code | like `muted` |

Everything else in the code has the colour `text`. The [picture above](#change-single-colours) is this theme.

## Motion

A theme can also say how the shelf moves. The light is always on the edge that changes: the lip of the shelf when it
comes, the line around the card that you choose, the cover of a secret, a card that you delete. One line beside the name
chooses the kind of light, the path and the pace:

```json
{
  "yobu": 1,
  "name": "Rust and Rain",
  "motion": "ocean",
  "dark": {
    "canvas": "#1a1614",
    "accent": "#e07a4f"
  }
}
```

| Motion | What you see | Our theme with it |
|---|---|---|
| `yobu` | a straight fold, quiet and quick; a secret lies under a plain card | Yobu |
| `blood` | heavy: it pulls down in two drops and lets go late | Blood |
| `ocean` | a tide that runs out sideways, with light on its crest | Ocean |
| `ember` | a glow that gathers below and then rises | Ember |
| `grove` | a leaf that unfurls from a corner | Grove |
| `iris` | a round opening that widens from the middle | Iris |
| `t3-chat` | a card that closes like a short answer | T3 Chat |

- Without the line a theme moves like `yobu`. So do the colours of the wallpaper.
- The light has the colours of the theme: mostly the accent, and white. There is nothing to set for it.
- Every motion goes with every theme, dark and light.
- What the shelf does, and what a key does, is the same with all of them. A key counts at once, whatever still moves.
- If you want less of it, choose **Motion** and **Quiet** on the page Themes. Then every theme moves like `yobu`.

## Can everything be read?

What Yobu works out can be read. What you set yourself is up to you. This finds what is hard to read:

```bash
yobu theme check ~/.config/yobu/themes/old-paper.json
```

It answers `All colors can be read`, or one line for each problem:

```text
Hard to read on the light side: muted on card, contrast 2.5 instead of 4.5
```

That means: on the light side, words in the colour `muted` are too close to the `card` behind them. Contrast is a
number. 1 is the same colour twice, 21 is black on white. Words need 4.5. The accent is an area and not a word, so it
needs 3.

What to do:

- On a dark side make the word lighter. On a light side make it darker.
- Or delete the line. Then Yobu works the colour out, and it can be read.
- `comment` and `number` follow `muted` and `star`. If one of them is named, change the one it follows.
- If many words are hard to read, the surface is the problem: you set `card` or `hover`, or the ground has a middle
  brightness.

Yobu never refuses a theme for this. You may use it anyway.

**Themes can't hide warnings.** Your colours are used exactly as you wrote them, but words that warn or ask can always be
read: where yours have less than 4.5, Yobu's own colours take their place, for these words and what is behind them only.
The command says where:

```text
On the light side Yobu uses its own colors for: what could not be kept, questions, why something is off, allowing a plugin, what a plugin changed
```

The two about plugins are for the page where a plugin is allowed, the cards and the full view of a list, and the card with what
a text tool made. They hold for the wallpaper's colours, too: there only the words that are too weak get lighter or darker.

Buttons that delete can always be seen. The way to another theme cannot be hidden either: the button for the settings,
**Themes** in it and the names of the themes can be seen even if everything has the same colour. `yobu theme use yobu` in
a terminal works too.

`Yobu does not know, and ignores: note` is only a hint. You wrote a name at the top of the file that Yobu does not use.
With `the motion lava` the file names a [motion](#motion) that your Yobu does not have: the theme moves like `yobu`.

## Give a theme to somebody else

Point at the picture of the theme and click the two sheets, or choose it with the keys and press Ctrl+C. Now it is on
your clipboard. Paste it into a chat, a forum or a file. Whoever copies it from there gets a card with the button **Use
this theme**.

A theme is only text with colours. It cannot start a program, open a file or use the network, so it is safe to try one
that you got from somebody.

Before you give one away:

- Give it a name of its own, and add `"by"` with yours.
- Run `yobu theme check`.
- Look at both sides, with a picture, a link, some code and a secret on the shelf.

## Bring one over from T3 Code or VS Code

You do not have to change anything by hand. Copy the theme and use it like one of ours. Yobu takes the colours that fit,
works out the rest, and saves it as a theme for Yobu.

### T3 Code

In the settings of T3 Code open the menu of a theme and choose **Export theme file**. Open that file, select all, copy.
Both sides come along if the theme has both.

```json
{
  "version": 1,
  "name": "Moss",
  "appearance": "dark",
  "colors": {
    "canvas": "#161b17",
    "accent": "#7fb069",
    "text": "#e3eadf",
    "textMuted": "#9aa895"
  },
  "variants": {
    "light": { "canvas": "#f6f8f3", "accent": "#3f7a2e" }
  }
}
```

becomes

```json
{
  "yobu": 1,
  "name": "Moss",
  "dark": {
    "canvas": "#161b17",
    "accent": "#7fb069",
    "colors": {
      "text": "#e3eadf",
      "muted": "#9aa895"
    }
  },
  "light": {
    "canvas": "#f6f8f3",
    "accent": "#3f7a2e"
  }
}
```

Its styles (`css`) and fonts stay behind: Yobu has no place for them.

### VS Code

1. Use the theme in VS Code.
2. Press Ctrl+Shift+P and run **Developer: Generate Color Theme From Current Settings**. A file opens.
3. Select all and copy.

Do not mind the many lines that start with `//`. The theme comes with one side, because a VS Code theme has only one.
For the other side bring over a second theme, or add a side by hand as in [the third
example](#3-night-harbor-from-vs-code).

You can also copy the file of an installed theme. It is in `~/.vscode/extensions`, in the folder `themes` of the
extension. Some of these files are only half a theme and build on another file. Then Yobu says
`The VS Code theme has no "editor.background".`, and the three steps above help.

### What is taken over

The ground, the accent, words, hints, errors and the colours of code. The surfaces are always worked out, because other
programs have other surfaces. A word that could not be read on the shelf is worked out too. A colour of code that is too
dim becomes a little lighter or darker, and keeps its hue.

## The command line

```bash
yobu theme list
```

shows all themes and which of them you use. The other commands take the first word of a line, or the name at its end:

```text
yobu          dark light  Yobu
ocean         dark light  Ocean (in use for light)
night-harbor  dark        Night Harbor (in use)
```

| Command | What it does |
|---|---|
| `yobu theme use ocean` | uses a theme for every side that it has |
| `yobu theme use ocean --light` | uses it only for light; `--dark` only for dark |
| `yobu theme use wallpaper` | uses the colours that Caelestia makes from the wallpaper |
| `yobu theme add sea.json` | adds a theme from a file, also one of T3 Code or VS Code |
| `yobu theme add sea.json --replace` | puts it in the place of yours with the same name; `--both` keeps both |
| `yobu theme show blood` | prints a theme |
| `yobu theme check sea.json` | finds mistakes, and colours that are hard to read |
| `yobu theme remove sea` | deletes one of your own, without Undo |

`add` and `check` also read what another command prints:

```bash
wl-paste | yobu theme add
```

To begin with one of ours and make it yours:

```bash
yobu theme show grove > my-grove.json    # change the name and some colours in it
yobu theme add my-grove.json
yobu theme use my-grove
```

The last command wants the name that you wrote into the file, here "My Grove", or the first word of its line in the
list.

What you choose is in `~/.config/yobu/config.toml`:

```toml
# "auto" is the wallpaper's colours where Caelestia makes them, else the themes below.
theme_source = "theme"

[theme]
light = "ocean"      # the first word of a line in the list, or the name of the theme
dark = "night-harbor"
mode = "desktop"     # or "light", "dark"
motion = "theme"     # or "yobu", the quiet one, for every theme
```

A shelf that is open changes when you save this file, so a script can change the theme too.

## Three examples, from start to end

### 1. Midnight Lemon, from two colours

You have a dark blue wallpaper with a yellow lamp in it.

1. Run `hyprpicker -a`, click on the dark blue. It is `#15151f`. Do it again for the lamp: `#ffd24a`.
2. Open a text editor and write the file:

   ```json
   {
     "yobu": 1,
     "name": "Midnight Lemon",
     "dark": {
       "canvas": "#15151f",
       "accent": "#ffd24a"
     }
   }
   ```

3. Select all, copy, open the shelf, click **Use this theme**.

You have the shelf from [the picture above](#make-your-first-theme). The star is green, the found words are yellow, and
everything can be read. You did not choose any of that.

### 2. Old Paper, with colours of your own

You want brown ink on old paper, and the same by candlelight for the evening.

1. Begin with the light side. Set the words, the hints and the star yourself, and save it as
   `~/.config/yobu/themes/old-paper.json`:

   ```json
   {
     "yobu": 1,
     "name": "Old Paper",
     "by": "Mira",
     "light": {
       "canvas": "#f4ecd8",
       "accent": "#8a3b12",
       "colors": {
         "text": "#33261a",
         "muted": "#a8987c",
         "star": "#b8860b"
       }
     }
   }
   ```

2. Run `yobu theme use old-paper`, and choose **Light** on the page Themes if your desktop is dark now. It looks nice,
   but the time on the cards and the notes in the code are pale. Ask Yobu:

   ```text
   $ yobu theme check ~/.config/yobu/themes/old-paper.json
   Old Paper: light
   Hard to read on the light side: muted on canvas, contrast 2.3 instead of 4.5
   Hard to read on the light side: muted on card, contrast 2.5 instead of 4.5
   Hard to read on the light side: muted on well, contrast 2.3 instead of 4.5
   Hard to read on the light side: muted on pane, contrast 2.4 instead of 4.5
   Hard to read on the light side: muted on raised, contrast 2.0 instead of 4.5
   Hard to read on the light side: star on card, contrast 2.9 instead of 4.5
   Hard to read on the light side: star on card with accent, contrast 2.3 instead of 4.5
   Hard to read on the light side: number on card, contrast 2.9 instead of 4.5
   Hard to read on the light side: comment on card, contrast 2.5 instead of 4.5
   On the light side Yobu uses its own colors for: what could not be kept, questions, why something is off, allowing a plugin, what a plugin changed
   ```

   Nine lines, but only two mistakes: `muted` and `star`. `comment` and `number` follow them. The last line names what is
   shown in Yobu's own colours until that is mended.

3. Make both darker: `muted` from `#a8987c` to `#6f5f45`, `star` from `#b8860b` to `#7d5700`. The left picture is
   before, the right one after.

   ![Old Paper with pale hints, and with hints that can be read](../assets/theme-paper-dim.webp)

4. Give the code a green and a violet, and add the dark side. Two colours are enough for it, and the same green and
   violet in a lighter tone:

   ```json
   {
     "yobu": 1,
     "name": "Old Paper",
     "by": "Mira",
     "light": {
       "canvas": "#f4ecd8",
       "accent": "#8a3b12",
       "colors": {
         "text": "#33261a",
         "muted": "#6f5f45",
         "star": "#7d5700"
       },
       "code": {
         "string": "#4f6b1f",
         "number": "#7a4fa0"
       }
     },
     "dark": {
       "canvas": "#1f1a14",
       "accent": "#e0a35c",
       "code": {
         "string": "#b5c982",
         "number": "#c9a9e8"
       }
     }
   }
   ```

5. `yobu theme check` now says `All colors can be read`. Run `yobu theme use old-paper` once more: the theme has a dark
   side now, and this chooses it for both.

![Old Paper, light and dark](../assets/theme-paper.webp)

### 3. Night Harbor, from VS Code

You like the theme of your editor. This is a short one. A real one has hundreds of lines, and that is no problem.

```json
{
  "name": "night-harbor",
  "type": "dark",
  "colors": {
    "editor.background": "#101d29",
    "editor.foreground": "#d5e3ec",
    "focusBorder": "#1f4a63",
    "button.background": "#4fb3d9",
    "descriptionForeground": "#93aab8"
  },
  "tokenColors": [
    { "scope": "comment", "settings": { "foreground": "#56707f", "fontStyle": "italic" } },
    { "scope": ["string", "string.quoted"], "settings": { "foreground": "#a5e075" } },
    { "scope": "constant.numeric", "settings": { "foreground": "#f78c6c" } },
    { "scope": ["keyword", "storage"], "settings": { "foreground": "#c792ea" } }
  ]
}
```

1. Copy it, open the shelf, click **Use this theme**.
2. Look at what Yobu made of it, with `yobu theme show night-harbor`:

   ```json
   {
     "yobu": 1,
     "name": "Night Harbor",
     "dark": {
       "canvas": "#101d29",
       "accent": "#4fb3d9",
       "colors": {
         "text": "#d5e3ec",
         "muted": "#93aab8"
       },
       "code": {
         "keyword": "#c792ea",
         "string": "#a5e075",
         "number": "#f78c6c",
         "comment": "#748f9e"
       }
     }
   }
   ```

   The frame colour of the editor, `#1f4a63`, was too dark for a ring on this ground, so the colour of its buttons
   became the accent. The notes in the code were too dim and became a little lighter.

3. It has no light side yet. Open `~/.config/yobu/themes/night-harbor.json`, put a comma behind the last bracket of
   `"dark"` and add one:

   ```json
   {
     "yobu": 1,
     "name": "Night Harbor",
     "dark": {
       "canvas": "#101d29",
       "accent": "#4fb3d9",
       "colors": {
         "text": "#d5e3ec",
         "muted": "#93aab8"
       },
       "code": {
         "keyword": "#c792ea",
         "string": "#a5e075",
         "number": "#f78c6c",
         "comment": "#748f9e"
       }
     },
     "light": {
       "canvas": "#eef4f8",
       "accent": "#17688c",
       "code": {
         "keyword": "#7a3fa8",
         "string": "#3f6b14",
         "number": "#a8431f"
       }
     }
   }
   ```

4. On the page Themes the picture has a sun now. Click the picture to use both sides.

## Let an AI assistant write one

Copy this text to your assistant and write what you want in the first line. Then copy the code block of its answer: the
shelf shows a card with **Use this theme**.

```text
Make a theme for the launcher and clipboard history Yobu. What I want: WRITE IT HERE, for example "a
rainy forest at dawn".

Answer with one JSON object in a code block and nothing else. The rules:

- "yobu": 1 and "name" (1 to 48 characters) are needed. "by" is optional.
- "motion" is optional: how the shelf moves. One of: yobu (quiet), blood (heavy), ocean (a
  tide), ember (a rising glow), grove (a leaf), iris (a round opening), t3-chat (short).
- There is a "dark" side, a "light" side, or both. Make both unless I say otherwise.
- Every side needs "canvas", the ground, and "accent", the colour of what is chosen. All
  other colours are worked out from these two, so leave out what does not need to be
  special.
- A side may have "colors" with any of these names, and no others: card, well, pane, raised,
  hover, line, text, soft, muted, onAccent, accentText, star, danger.
- A side may have "code" with any of these names, and no others: keyword, string, number,
  comment.
- Every colour is a string like "#1a2b3c". No transparency, no names of colours, no rgb().
- The canvas of the dark side is very dark, that of the light side very light. The accent
  has a contrast of at least 3 with its canvas, so the light side usually needs a darker
  accent than the dark one.
- text, soft, muted, accentText, star, danger and the colours in "code" are words and icons:
  they need a contrast of at least 4.5 (WCAG) with card and canvas. On a dark side make them
  light, on a light side dark.
- card, raised, hover and line are close to the canvas. Set them only if I ask for it.

An example:

{
  "yobu": 1,
  "name": "Rainy Forest",
  "motion": "grove",
  "dark": {
    "canvas": "#111a17",
    "accent": "#6fc3a0",
    "colors": { "star": "#e6c36a" },
    "code": { "string": "#b9d98a", "number": "#e6a07a" }
  },
  "light": {
    "canvas": "#eff5f1",
    "accent": "#1f6f52",
    "code": { "string": "#47691a", "number": "#96481c" }
  }
}
```

If Yobu does not like the answer, give the message back to the assistant. It names the line and says what is wrong.

## What the messages mean

A message about a file begins with the line of the mistake, like `Line 6:`. Yobu says the first mistake that it finds.
After you mend it there may be another one.

### The text of the file

| Yobu says | What to do |
|---|---|
| `A theme starts with { and ends with }.` | You copied something else, or only a part. Select all of the text and copy again. |
| `This is not valid JSON from here on: …` | Look just before the words that it shows. Most often a comma between two lines is missing, there are two of them, or a quote `"` is missing. |
| `The file ends too early.` | A closing `}` or a quote is missing. Every `{` needs its `}`. |
| `This comment never ends.` | A note that begins with `/*` has to end with `*/`. For a short note take `//`. |
| `A theme has at most 256 KB.` | This is much more than any theme needs. You probably copied something else. |
| `The file is not UTF-8 text.` | Save the file as UTF-8 in your editor. |
| `The file cannot be read, or has more than 256 KB.` | Look at who may read the file, and how large it is. |

### What a theme needs

| Yobu says | What to do |
|---|---|
| `This is not a theme: "yobu": 1 is missing.` | Write `"yobu": 1,` as the first line after `{`. |
| `"yobu" has to be 1, the version of the format.` | Write `1` without quotes. |
| `This theme needs a newer Yobu.` | The theme uses something that your Yobu does not know. Update Yobu. |
| `The theme has no "name".` | Add `"name": "My Theme",`. |
| `"name" is empty.` | Write a name with at least one letter, digit or sign. |
| `"name" has to be text in quotes.` | Write `"name": "My Theme"`, with the quotes. The same goes for `"by"` and `"motion"`. |
| `"name" is longer than 48 characters.` | Make it shorter. |
| `"name" has a character that cannot be seen.` | Such characters sneak in when you copy from web pages. Delete the name and type it. |
| `"name" is there twice.` | Delete one of the two lines. Any name can be there only once. |
| `The theme has neither "dark" nor "light".` | Add at least one side. |
| `"dark" has to start with { and end with }.` | A side, `"colors"` and `"code"` are lists of names in `{ }`. |
| `"dark" needs a "canvas".` | Add the ground of this side. |
| `"light" needs an "accent".` | Add the accent of this side. |

### Colours

| Yobu says | What to do |
|---|---|
| `There is no "colours". Did you mean "colors"?` | A slip of the finger. Take the name that it offers. |
| `There is no "onaccent". Did you mean "onAccent"?` | Small and capital letters count. |
| `There is no "zebra". There are: keyword, string, number, comment.` | Take one of these names. |
| `"text" belongs in "colors".` | Put the line between the brackets of `"colors": { }`. |
| `"string" belongs in "code".` | Put the line between the brackets of `"code": { }`. |
| `"accent" belongs beside "colors".` | Put `canvas` and `accent` directly into the side, before `"colors"`. |
| `"red" is not a color. Write #rrggbb, #rgb or oklch(0.62 0.2 25).` | Yobu does not know names of colours, and neither `rgb()` nor `hsl()`. Write it with `#`. |
| `"#ffd24a" has a space around it. Take it away.` | Nothing may stand between the quotes but the colour. |
| `"canvas" has to be a color in quotes.` | Write `"canvas": "#15151f"`, with the quotes. |
| `"#00000080" is see-through. The colors of a theme are solid: write #rrggbb.` | Leave out the last two digits. |

### Themes of T3 Code and VS Code

| Yobu says | What to do |
|---|---|
| `"appearance" has to be "light" or "dark".` | The theme of T3 Code does not say which side it is. Export it again. |
| `The theme has no "colors".` | Only a part of the theme of T3 Code was copied. Export it again. |
| `"canvas" has to be a color like #rrggbb.` | The theme of T3 Code has a colour that is written in a way Yobu does not know. Write that one as `#rrggbb`. |
| `The VS Code theme has no "editor.background".` | The file builds on another one. Use **Developer: Generate Color Theme From Current Settings**, as [above](#vs-code). |
| `"editor.background" has to be a color like #rrggbb.` | Write it as `#rrggbb`. |

### Files, adding, choosing

| Yobu says | What to do |
|---|---|
| `Only small letters, digits and hyphens can be in the name of the file.` | Call it `my-theme.json`, not `My Theme.json`. The name that you see is in the file. |
| `Yobu has a theme with this name. Give the file another one.` | `ocean.json` or `wallpaper.json` is taken. Rename your file. |
| `There is no text on the clipboard.` | Copy the text of the theme first, not the file or a picture of it. |
| `you have another theme called Sea (sea): say --replace or --both` | Run `yobu theme add` again with one of them. Between the brackets is its file, without `.json`. |
| `several themes are called Sea. Say which one: sea, sea-by-hand` | Run the command again with one of these words. |
| `there are too many themes: remove one first` | Yobu keeps 100 of your own. |
| `there is no theme called sea` | `yobu theme list` shows what there is. |
| `Night Harbor has no light side` | Leave out `--light`, or add a light side. |
| `the colors of the wallpaper have no dark and light side` | Leave out `--light` or `--dark`. |
| `nothing makes colors from the wallpaper here: that is a part of Caelestia` | Without Caelestia there are no such colours. Choose a theme. |
| `only your own themes can be removed` | The seven that come with Yobu stay. |
| `there is no theme of your own with this name` | It is gone already, or has another name. |
| `the theme is no longer in the history` | The card was deleted meanwhile. Copy the theme again. |
| `Unable to connect to the Yobu daemon` | Yobu is not running: `systemctl --user start yobu`. |

### No message, but something is not right

- **The card of a copied theme looks like any other code.** Then the text is no whole theme:
  `wl-paste | yobu theme check` says why. If you copied it before you updated Yobu, copy it again.
- **My theme is not on the page.** Files that are no themes stand above the pictures, with the reason. If yours is not
  there either, look at whether the file is in `~/.config/yobu/themes` and ends in `.json`.
- **I changed the file and nothing happens.** Look at whether you use this theme for the side that you see now.
- **A question or a warning has other colours than the rest.** Those of the theme are too hard to read there:
  [Can everything be read?](#can-everything-be-read)
- **The shelf has Yobu's own colours.** The file of your theme is broken, gone, or has no such side.
- **The shelf does not follow the desktop.** Ask your desktop what it says:

  ```bash
  gdbus call --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop \
    --method org.freedesktop.portal.Settings.Read org.freedesktop.appearance color-scheme
  ```

  1 is dark, 2 is light, 0 means that it does not say. An error means that no portal is running, or none that knows
  this: `xdg-desktop-portal-gtk` does.