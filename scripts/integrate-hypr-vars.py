#!/usr/bin/env python3
"""Disable Caelestia's legacy clipboard keybindings without replacing user vars."""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import tempfile

START = "    -- BEGIN yobu clipboard overrides (managed)"
END = "    -- END yobu clipboard overrides (managed)"
BLOCK = """    -- BEGIN yobu clipboard overrides (managed)
    kbClipboard = false,
    kbClipboardDel = false,
    kbClipboardPasteLatest = false,
    -- END yobu clipboard overrides (managed)"""


def transform(source: str, install: bool) -> str:
    start = source.find(START)
    end = source.find(END)
    if (start < 0) != (end < 0):
        raise ValueError("found only one Yobu variable marker")
    if start >= 0:
        end += len(END)
        source = source[:start].rstrip() + "\n" + source[end:].lstrip("\n")
    if not install:
        return source
    closing = source.rfind("}")
    if closing < 0 or "return" not in source[:closing]:
        raise ValueError("expected a Lua return table")
    return source[:closing].rstrip() + "\n" + BLOCK + "\n" + source[closing:]


def write_atomic(path: Path, text: str) -> None:
    mode = path.stat().st_mode & 0o777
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
        source = path.read_text(encoding="utf-8")
        result = transform(source, args.mode == "install")
        if result != source:
            write_atomic(path, result)
            print(f"Updated {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

