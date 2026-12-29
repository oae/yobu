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
-- Open Yobu's clipboard shelf on the focused monitor. The key goes straight to the daemon, which is 10 ms sooner
-- than starting a shell and a program; hl.dsp.exec_cmd("yobu toggle") does the same.
-- Yobu's settings can name other keys than these.
do
    local usual, keys = "SUPER + SHIFT + V", nil
    local file = io.open((os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/yobu/config.toml")
    if file then
        for line in file:lines() do
            if line:match("^%s*%[") then break end
            local named = line:match('^%s*shortcut%s*=%s*"([%w+ ]+)"')
            -- A key alone would be gone from every program.
            if named and (named:find("+", 1, true) or named:match("^F[12]%d$")) then
                keys = named:gsub(" ", ""):gsub("Page", "Page_"):gsub("+", " + ")
            end
        end
        file:close()
    end
    local opens = function(with) hl.bind(with, hl.dsp.global("yobu:toggle"), { description = "Yobu" }) end
    if not (keys and pcall(opens, keys)) then opens(usual) end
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


def replace_block(source: str, install: bool) -> str:
    start = source.find(START)
    end = source.find(END)
    if (start < 0) != (end < 0):
        raise ValueError("found only one Yobu managed marker")
    if start >= 0:
        end += len(END)
        if install:
            return source[:start] + BLOCK + source[end:]
        source = source[:start].rstrip() + "\n" + source[end:].lstrip("\n")
    if install:
        source = source.rstrip() + "\n\n" + BLOCK + "\n"
    return source


def write_atomic(path: Path, text: str) -> None:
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
    parser.add_argument("mode", choices=("install", "remove"))
    parser.add_argument("paths", nargs="+")
    args = parser.parse_args()
    for raw in args.paths:
        path = Path(raw).expanduser()
        source = path.read_text(encoding="utf-8") if path.exists() else ""
        result = replace_block(source, args.mode == "install")
        if result != source:
            write_atomic(path, result)
            print(f"Updated {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
