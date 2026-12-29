#!/usr/bin/env python3
"""Remove only Clipboard from Caelestia's recorded component selection."""

from __future__ import annotations

import json
import os
from pathlib import Path
import tempfile
import argparse


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=("disable", "enable"), nargs="?", default="disable")
    args = parser.parse_args()
    state_home = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state"))
    path = state_home / "caelestia/dots-state.json"
    if not path.exists():
        return 0
    data = json.loads(path.read_text(encoding="utf-8"))
    # Caelestia CLI 2.0 writes a versioned file, and its clipboard component only
    # names packages (cliphist, wl-clipboard): there is nothing to switch off.
    if "version" in data:
        return 0
    components = data.get("enabled_components", [])
    if args.mode == "disable":
        updated = [item for item in components if item != "clipboard"]
    else:
        updated = components if "clipboard" in components else [*components, "clipboard"]
    if components == updated:
        return 0
    data["enabled_components"] = updated
    fd, temporary = tempfile.mkstemp(prefix=".dots-state.", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(data, handle, indent=2)
            handle.write("\n")
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(temporary, 0o600)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)
    print(f"{args.mode.title()}d Caelestia's clipboard component state")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
