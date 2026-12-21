#!/usr/bin/env python3
"""Replace equal-length text inside .comment without changing the ELF layout."""

import argparse
import struct
from pathlib import Path


def comment_range(data: bytes) -> tuple[int, int]:
    if data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        raise SystemExit("only little-endian ELF64 is supported by this helper")

    e_shoff = struct.unpack_from("<Q", data, 0x28)[0]
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", data, 0x3A)
    if not e_shoff or not e_shnum or not e_shstrndx:
        raise SystemExit("section table is unavailable")

    def section(index: int) -> tuple[int, int, int, int]:
        offset = e_shoff + index * e_shentsize
        (name, kind, flags, addr, file_offset, size) = struct.unpack_from(
            "<IIQQQQ", data, offset
        )
        return name, kind, file_offset, size

    shstr_name, _, shstr_offset, shstr_size = section(e_shstrndx)
    del shstr_name
    strings = data[shstr_offset : shstr_offset + shstr_size]

    for index in range(e_shnum):
        name, _, offset, size = section(index)
        end = strings.find(b"\0", name)
        if end < 0:
            continue
        if strings[name:end] == b".comment":
            return offset, size
    raise SystemExit(".comment not found")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("input")
    parser.add_argument("output")
    parser.add_argument("old")
    parser.add_argument("new")
    args = parser.parse_args()

    if len(args.old) != len(args.new):
        raise SystemExit("old and new text must have equal byte length")

    source = Path(args.input).read_bytes()
    data = bytearray(source)
    offset, size = comment_range(data)
    old = args.old.encode("ascii")
    new = args.new.encode("ascii")
    count = data[offset : offset + size].count(old)
    if count == 0:
        raise SystemExit(f"text not found in .comment: {args.old}")

    start = offset
    end = offset + size
    replaced = data[start:end].replace(old, new)
    data[start:end] = replaced
    if len(data) != len(source):
        raise SystemExit("file size changed unexpectedly")

    Path(args.output).write_bytes(data)
    print(f"patched {count} occurrence(s) inside .comment; file size={len(data)}")


if __name__ == "__main__":
    main()
