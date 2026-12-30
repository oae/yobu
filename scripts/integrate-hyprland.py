#!/usr/bin/env python3
"""Idempotently manage Yobu's small Caelestia Hyprland override block."""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import tempfile

START = "-- BEGIN yobu (managed)"
END = "-- END yobu (managed)"
BLOCK = """-- BEGIN yobu (managed)
-- Open Yobu on the focused monitor. The key goes straight to the daemon, which is 10 ms sooner
-- than starting a shell and a program; hl.dsp.exec_cmd("yobu toggle") does the same.
-- Yobu's settings can name other keys: those it has checked stand in this file, and nothing else counts.
do
    local opens = function(keys) return hl.bind(keys, hl.dsp.global("yobu:toggle"), { description = "Yobu" }) end
    local file = io.open((os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")) .. "/yobu/shortcut")
    local keys = file and file:read("l")
    if file then file:close() end
    -- Yobu takes this one away, and no other, when other keys are chosen.
    yobu_bound = keys and keys:match("^[%w_+ ]+$") and opens(keys) or opens("SUPER + SHIFT + V")
end
-- Blur only Yobu's translucent layer surface, and leave its motion to Yobu.
hl.layer_rule({ match = { namespace = "^yobu$" }, blur = true, ignore_alpha = 0.14, no_anim = true })
-- The settings are a window of their own, in the middle and not tiled.
hl.window_rule({ match = { class = "^yobu$" }, float = true, center = true })
-- Caelestia's stock exec module starts cliphist unconditionally. Retire only
-- those legacy watchers; the old database remains untouched.
hl.on("hyprland.start", function()
    hl.exec_cmd("pkill -f '^wl-paste --type (text|image) --watch cliphist store$' || true")
end)
-- END yobu (managed)"""


# Without Caelestia nobody else's clipboard history is stopped.
PLAIN = BLOCK[: BLOCK.index("-- Caelestia's stock")] + END


def replace_block(source: str, install: bool, block: str = BLOCK) -> str:
    start = source.find(START)
    end = source.find(END)
    if (start < 0) != (end < 0):
        raise ValueError("found only one Yobu managed marker")
    if start >= 0:
        end += len(END)
        if install:
            return source[:start] + block + source[end:]
        source = source[:start].rstrip() + "\n" + source[end:].lstrip("\n")
    if install:
        source = (source.rstrip() + "\n\n" + block + "\n").lstrip("\n")
    return source


def write_atomic(path: Path, text: str) -> None:
    # A link into a folder of dotfiles stays one.
    path = path.resolve()
    path.parent.mkdir(parents=True, exist_ok=True)
    mode = path.stat().st_mode & 0o777 if path.exists() else 0o600
    fd, temporary = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(temporary, mode)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=("install", "plain", "remove"))
    parser.add_argument("paths", nargs="+")
    args = parser.parse_args()
    for raw in args.paths:
        path = Path(raw).expanduser()
        source = path.read_text(encoding="utf-8") if path.exists() else ""
        result = replace_block(source, args.mode != "remove", PLAIN if args.mode == "plain" else BLOCK)
        if result != source:
            write_atomic(path, result)
            print(f"Updated {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
