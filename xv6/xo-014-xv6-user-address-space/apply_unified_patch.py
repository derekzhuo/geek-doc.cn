#!/usr/bin/env python3
"""Apply the experiment's small unified diff without requiring patch(1)."""

import re
import sys
from pathlib import Path


def apply_section(root, section, index):
    lines = section.strip("\n").splitlines()
    if len(lines) < 4 or not lines[0].startswith("--- a/"):
        raise ValueError(f"section {index}: expected --- a/ header")
    if not lines[1].startswith("+++ b/"):
        raise ValueError(f"section {index}: expected +++ b/ header")
    relative = lines[1][6:]
    if not relative or relative.startswith("/") or ".." in Path(relative).parts:
        raise ValueError(f"unsafe patch path: {relative}")
    target = root / relative
    if not target.is_file():
        raise ValueError(f"target does not exist: {target}")
    text = target.read_text(encoding="utf-8")
    if "\r" in text:
        raise ValueError(f"expected LF source: {relative}")
    source = text.splitlines()
    hunks = []
    current = None

    for line in lines[2:]:
        if line.startswith("@@"):
            match = re.match(r"@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", line)
            if not match:
                raise ValueError(f"unsupported hunk header: {line}")
            current = {"old_start": int(match.group(1)), "lines": []}
            hunks.append(current)
        elif current is not None:
            if not line:
                line = " "
            if line[0] not in " -+":
                continue
            current["lines"].append(line)

    if not hunks:
        raise ValueError(f"{relative}: no hunks")

    cursor = 0
    for hunk_number, hunk in enumerate(hunks, 1):
        old = [line[1:] for line in hunk["lines"] if line[0] in " -"]
        new = [line[1:] for line in hunk["lines"] if line[0] in " +"]
        candidates = [
            position
            for position in range(cursor, len(source) - len(old) + 1)
            if source[position:position + len(old)] == old
        ]
        if not candidates:
            raise ValueError(
                f"{relative}: hunk {hunk_number} does not match; "
                f"expected old line {hunk['old_start']}"
            )
        if len(candidates) > 1:
            raise ValueError(f"{relative}: hunk {hunk_number} is ambiguous")
        position = candidates[0]
        source[position:position + len(old)] = new
        cursor = position + len(new)
        print(f"{relative}: applied hunk {hunk_number} at line {position + 1}")

    target.write_text("\n".join(source) + "\n", encoding="utf-8")


def main():
    if len(sys.argv) != 3:
        print(f"usage: {sys.argv[0]} SOURCE_ROOT PATCH", file=sys.stderr)
        return 2
    root = Path(sys.argv[1])
    patch_text = Path(sys.argv[2]).read_text(encoding="utf-8")
    sections = re.split(r"(?m)^(?=--- a/)", patch_text)
    count = 0
    try:
        for index, section in enumerate(sections, 1):
            if section.strip():
                apply_section(root, section, index)
                count += 1
    except ValueError as exc:
        print(f"patch failed: {exc}", file=sys.stderr)
        return 1
    print(f"patched {count} files")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
