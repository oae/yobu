# Plugin SDK

A plugin with code is written in Blood. The kit builds it; Yobu does not start any yet.

```bash
yobu plugin new sorter          # actions for texts; `yobu plugin new sorter look` for a look of cards
cd sorter
blood test
yobu plugin build               # build/plugin.json, build/x64.img, build/arm64.img
yobu plugin digest build        # 64 letters and digits that stand for these three files
```

It needs Blood 0.0.22, clang and lld, on Linux. `main.blood` has the code: for each action a function with the name that
`plugin.json` gives as its `id`, a text in and a text out, or one function `look` that says which parts of a card get a
colour and what the card is called. It runs as fast as Yobu itself. There are no files, no network and no clock.

- `plugin.json` has at most 4 KB, and a key that Yobu does not know is refused. An action has an `id`, a `label`
  and the kinds of clips it is `for`: `text`, `code`, `url`, `color`, `emoji`, `html`, `email`, `phone`, `data-url`.
- A look is `for` kinds and languages, like `code/json`, and `names` has all that it may call a card: kinds and languages
  again, or `own`, the plugin's own name. Yobu writes them and puts their marks on the card.
- `icon` may be left out. It is `text` or one of the languages that have a mark: `c`, `cpp`, `csharp`, `css`, `dart`,
  `docker`, `go`, `html`, `java`, `javascript`, `json`, `kotlin`, `lua`, `php`, `powershell`, `python`, `ruby`, `rust`,
  `shell`, `solidity`, `sql`, `swift`, `typescript`, `vue`, `zig`.
- The name of a plugin and each label have at most 24 letters. What sounds like Yobu's own words, "Yobu", "Secret" or
  "Checked", is refused, look-alike letters included.
- A text may have 1 MB, an answer 4 MB, and an action one second. A look sees up to 24 cards at once, each as it is shown.
- A mistake that Blood finds, too little memory or too much time end the plugin, and nothing of its answer counts. One for
  looks that goes on working after its answer is ended, too. A function that fails says that nothing can be done with this
  text.
- **Only text in Blood is built**: no C, no assembler, no binary files, no other packages, and no options for the compiler or
  the linker. So everybody can build a plugin again from its source, and with the same clang and lld it is the same file.
- The images are for processors with x86-64-v3 or Armv8.2. On an older one Yobu says so.
- The image for ARM is built beside the other one. Try it on such a computer before you give it to others.
