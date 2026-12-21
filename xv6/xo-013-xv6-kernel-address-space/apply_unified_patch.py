#!/usr/bin/env python3
"""Apply the small, single-file unified diff without git or patch(1)."""

import re
import sys
from pathlib import Path


def main():
    if len(sys.argv) != 3:
        print(f"usage: {sys.argv[0]} SOURCE_ROOT PATCH", file=sys.stderr)
        return 2

    root = Path(sys.argv[1])
    patch_path = Path(sys.argv[2])
    patch_lines = patch_path.read_text(encoding="utf-8").splitlines()
    if len(patch_lines) < 4 or not patch_lines[0].startswith("--- a/"):
        print("expected a --- a/... header", file=sys.stderr)
        return 2
    if not patch_lines[1].startswith("+++ b/"):
        print("expected a +++ b/... header", file=sys.stderr)
        return 2

    relative = patch_lines[1][6:]
    target = root / relative
    if not target.is_file():
        print(f"target does not exist: {target}", file=sys.stderr)
        return 2

    text = target.read_text(encoding="utf-8")
    if "\r" in text:
        print("this applier expects LF source files", file=sys.stderr)
        return 2
    source = text.splitlines()
    hunks = []
    current = None

    for line in patch_lines[2:]:
        if line.startswith("@@"):
            match = re.match(r"@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", line)
            if not match:
                print(f"unsupported hunk header: {line}", file=sys.stderr)
                return 2
            current = {"old_start": int(match.group(1)), "lines": []}
            hunks.append(current)
        elif current is not None:
            if not line:
                print("patch contains an unexpected empty line", file=sys.stderr)
                return 2
            if line[0] not in " -+":
                continue
            current["lines"].append(line)

    if not hunks:
        print("patch has no hunks", file=sys.stderr)
        return 2

    cursor = 0
    for index, hunk in enumerate(hunks, 1):
        old = [line[1:] for line in hunk["lines"] if line[0] in " -"]
        new = [line[1:] for line in hunk["lines"] if line[0] in " +"]
        candidates = [
            position
            for position in range(cursor, len(source) - len(old) + 1)
            if source[position:position + len(old)] == old
        ]
        if not candidates:
            print(f"hunk {index} does not match the source", file=sys.stderr)
            return 1
        if len(candidates) > 1:
            print(f"hunk {index} matches more than one location", file=sys.stderr)
            return 1
        position = candidates[0]
        source[position:position + len(old)] = new
        cursor = position + len(new)
        print(f"applied hunk {index} at source line {position + 1}")

    target.write_text("\n".join(source) + "\n", encoding="utf-8")
    print(f"patched {relative}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
