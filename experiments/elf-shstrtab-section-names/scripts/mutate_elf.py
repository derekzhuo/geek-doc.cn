#!/usr/bin/env python3
"""Create controlled, non-executed ELF corruption copies for readelf tests."""

import hashlib
import struct
import sys
from pathlib import Path

from elf_names import parse_elf64


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def main(source, destination, case):
    info = parse_elf64(source)
    data = bytearray(Path(source).read_bytes())
    sections = info["sections"]
    names = {item["name"]: item for item in info["names"]}
    shstr = info["shstrtab"]
    eh = info["ehdr"]

    if case == "name-oob":
        target = names[".text"]
        section = sections[target["index"]]
        offset = section["shdr_offset"]
        old = section["sh_name"]
        new = shstr["sh_size"] + 32
        struct.pack_into("<I", data, offset, new)
        print(
            f"MUTATION case={case} target=.text field=sh_name "
            f"file_offset={offset} old={old} new={new} "
            f"shstrtab_size={shstr['sh_size']}"
        )

    elif case == "name-midstring":
        target = names[".text"]
        section = sections[target["index"]]
        offset = section["shdr_offset"]
        old = section["sh_name"]
        start = shstr["sh_offset"] + old
        assert data[start:start + 6] == b".text\0"
        new = old + 1
        struct.pack_into("<I", data, offset, new)
        print(
            f"MUTATION case={case} target=.text field=sh_name "
            f"file_offset={offset} old={old} new={new} "
            "expected_name='text'"
        )

    elif case == "unterminated-last":
        offset = shstr["sh_offset"] + shstr["sh_size"] - 1
        old = data[offset]
        assert old == 0, f"last shstrtab byte is {old}, expected NUL"
        data[offset] = ord("X")
        tail_names = [
            item["name"] for item in info["names"]
            if item["nul_offset"] == shstr["sh_size"] - 1
        ]
        print(
            f"MUTATION case={case} target=.shstrtab last byte "
            f"file_offset={offset} old={old} new={data[offset]} "
            f"names_losing_terminator={tail_names}"
        )

    elif case == "shstrndx-not-strtab":
        target = names[".symtab"]
        section = sections[target["index"]]
        offset = 62
        old = eh["e_shstrndx"]
        new = target["index"]
        struct.pack_into("<H", data, offset, new)
        print(
            f"MUTATION case={case} field=e_shstrndx file_offset={offset} "
            f"old={old} new={new} target=.symtab "
            f"target_sh_type={section['sh_type']}"
        )

    elif case == "shstrndx-oob":
        offset = 62
        old = eh["e_shstrndx"]
        new = len(sections) + 8
        assert new < 0xFF00
        struct.pack_into("<H", data, offset, new)
        print(
            f"MUTATION case={case} field=e_shstrndx file_offset={offset} "
            f"old={old} new={new} e_shnum={len(sections)}"
        )

    else:
        raise SystemExit(f"unknown mutation case: {case}")

    Path(destination).write_bytes(data)
    print(f"written={destination} size={len(data)} sha256={sha256(data)}")
    print("STATIC_ONLY: do not execute this mutated file")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit("usage: mutate_elf.py <source> <destination> <case>")
    raise SystemExit(main(*sys.argv[1:]))
