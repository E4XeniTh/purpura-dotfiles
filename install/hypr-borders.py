#!/usr/bin/env python3
"""Hyprland's border colors from a hyprland.lua, recolored.

What purpura.sh --recolor-live keeps in ~/.local/state/purpura/hypr-borders.lua
for ~/.config/hypr/purpura-live.lua to hand Hyprland (at once, and after every
reload) - so the borders follow a color picked in Settings > General > Accent
without rewriting hyprland.lua, which would make Hyprland reload and put the
monitors back to hyprland.lua's own layout.

Prints the first active_border and inactive_border values the file sets,
moved from one highlight to another as recolor.py moves them, as Lua table
fields: `active_border = { colors = { "rgba(...)", ... }, angle = 45 },
inactive_border = "rgba(...)"`. Prints nothing when it finds neither.

With --as-is, it prints them as they are instead: what the shell fades
Hyprland's borders from, moving each color to its own as it goes
(components/common/Theme.qml).

usage:
  hypr-borders.py --from 9600fa --to 00c8ff ~/.config/hypr/hyprland.lua
  hypr-borders.py --as-is ~/.config/hypr/hyprland.lua
"""

import argparse
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True  # no __pycache__ in the checkout
sys.path.insert(0, str(Path(__file__).resolve().parent))
import recolor  # noqa: E402  (beside this file)


def strip_comment(line):
    """The line without a trailing -- comment (outside a string)."""
    quote = None
    for i, c in enumerate(line):
        if quote:
            if c == quote:
                quote = None
        elif c in "\"'":
            quote = c
        elif line.startswith("--", i):
            return line[:i]
    return line


def value_at(text, start):
    """The Lua value starting at text[start]: a {...} table (braces
    balanced) or a quoted string."""
    while start < len(text) and text[start] in " \t\n":
        start += 1
    if start >= len(text):
        return None
    if text[start] in "\"'":
        end = text.find(text[start], start + 1)
        return text[start:end + 1] if end > 0 else None
    if text[start] == "{":
        depth = 0
        for i in range(start, len(text)):
            if text[i] == "{":
                depth += 1
            elif text[i] == "}":
                depth -= 1
                if depth == 0:
                    return text[start:i + 1]
    return None


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--from", dest="source")
    parser.add_argument("--to", dest="target")
    parser.add_argument("--as-is", action="store_true", help="print them unchanged")
    parser.add_argument("file", type=Path)
    args = parser.parse_args()

    rc = None
    if not args.as_is:
        if not args.source or not args.target:
            parser.error("--from and --to are required (or --as-is)")
        try:
            rc = recolor.Recolor(recolor.parse_hex(args.source), recolor.parse_hex(args.target))
        except ValueError as error:
            print(f"hypr-borders: {error}", file=sys.stderr)
            return 2

    text = "\n".join(strip_comment(line) for line in
                     args.file.read_text(encoding="utf-8", errors="surrogateescape").splitlines())
    fields = []
    for key in ("active_border", "inactive_border"):
        match = re.search(r"\b" + key + r"\s*=", text)
        value = value_at(text, match.end()) if match else None
        if value:
            if rc:
                value, _ = recolor.recolor_text(value, [recolor.hypr_rgb], rc)
            fields.append(f"{key} = {' '.join(value.split())}")
    if fields:
        print(", ".join(fields))
    return 0


if __name__ == "__main__":
    sys.exit(main())
