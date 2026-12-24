# Plugin SDK

Plugins are provider processes, not shell extensions. Install manifests below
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
buttons. HTML, JavaScript, file URLs, UI code, shaders, and arbitrary commands are
not accepted as previews.

Clipboard payload bytes require a separate future `clipboard.read` capability;
it will be denied by default, scoped to a user-selected item, and size bounded.
Password-manager providers should return secret references and invoke the
manager's own secure fill/copy flow rather than returning plaintext secrets.
