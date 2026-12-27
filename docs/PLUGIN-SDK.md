# Plugin SDK

Two kinds stand side by side for now: plugins in Blood, which the kit builds and Yobu does not start yet, and the older
provider processes further below.

## Plugins in Blood

```bash
yobu plugin new sorter          # actions for texts; `yobu plugin new sorter look` for a look of cards
cd sorter
blood test
yobu plugin build               # build/plugin.json, build/x64.img, build/arm64.img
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
  the linker. So everybody can build a plugin again from its source and see that it is the same file.
- The images are for processors with x86-64-v3 or Armv8.2. On an older one Yobu says so.
- The image for ARM is built beside the other one. Try it on such a computer before you give it to others.

## Provider processes

Plugins of this kind are provider processes, not shell extensions. Install manifests below
`$XDG_DATA_HOME/yobu/plugins/<id>/manifest.json`.

```json
{
  "schema": 1,
  "id": "dev.example.commands",
  "name": "Commands",
  "version": "1.0.0",
  "executable": "provider",
  "capabilities": ["query", "activate"],
  "filesystem": []
}
```

Yobu validates IDs, manifest size, private ownership/mode, and capabilities
before launching the executable through Bubblewrap. Network is unavailable.
The v1 runtime denies non-empty `filesystem` requests until an explicit
user-grant store and review UI land; declaring a path never grants it by
itself. A plugin must answer JSON-RPC 2.0 requests on stdin/stdout:

- `provider.initialize` receives the protocol version and current theme roles.
- `provider.search` receives a bounded query and result limit.
- `provider.actions` receives an opaque provider item ID.
- `provider.activate` receives an item ID and declared action ID.

Responses contain declarative item envelopes. Supported preview primitives are
plain text, icon, thumbnail handle, color swatch, key/value metadata, and action
buttons. HTML, scripts, file URLs, UI code, shaders, and arbitrary commands are
not accepted as previews.

Clipboard payload bytes require a separate future `clipboard.read` capability;
it will be denied by default, scoped to a user-selected item, and size bounded.
Password-manager providers should return secret references and invoke the
manager's own secure fill/copy flow rather than returning plaintext secrets.
