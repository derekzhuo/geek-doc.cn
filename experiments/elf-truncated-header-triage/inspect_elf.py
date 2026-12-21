#!/usr/bin/env python3
"""Report which ELF header bytes and raw table ranges are actually present."""

import struct
import sys
from pathlib import Path

FIELD_RANGES = {
    64: [
        (0, 16, "e_ident"),
        (16, 18, "e_type"),
        (18, 20, "e_machine"),
        (20, 24, "e_version"),
        (24, 32, "e_entry"),
        (32, 40, "e_phoff"),
        (40, 48, "e_shoff"),
        (48, 52, "e_flags"),
        (52, 54, "e_ehsize"),
        (54, 56, "e_phentsize"),
        (56, 58, "e_phnum"),
        (58, 60, "e_shentsize"),
        (60, 62, "e_shnum"),
        (62, 64, "e_shstrndx"),
    ],
    52: [
        (0, 16, "e_ident"),
        (16, 18, "e_type"),
        (18, 20, "e_machine"),
        (20, 24, "e_version"),
        (24, 28, "e_entry"),
        (28, 32, "e_phoff"),
        (32, 36, "e_shoff"),
        (36, 40, "e_flags"),
        (40, 42, "e_ehsize"),
        (42, 44, "e_phentsize"),
        (44, 46, "e_phnum"),
        (46, 48, "e_shentsize"),
        (48, 50, "e_shnum"),
        (50, 52, "e_shstrndx"),
    ],
}


def available_fields(size, fields):
    names = []
    for start, end, name in fields:
        if size >= end:
            names.append(name)
        elif size > start:
            names.append(f"{name}(partial:{size - start}/{end - start})")
    return ",".join(names) if names else "none"


def main():
    if len(sys.argv) != 2:
        raise SystemExit(f"usage: {sys.argv[0]} <elf-prefix>")

    path = Path(sys.argv[1])
    data = path.read_bytes()
    size = len(data)
    print(f"file={path.name} size={size}")

    if size < 5 or data[:4] != b"\x7fELF":
        print("identity=magic-incomplete-or-mismatch; cannot select header layout")
        print(f"available_fields={available_fields(size, FIELD_RANGES[64])}")
        return

    elf_class = data[4]
    if elf_class == 2:
        ehsize, endian, prefix = 64, "<" if data[5] == 1 else ">", "ELF64"
    elif elf_class == 1:
        ehsize, endian, prefix = 52, "<" if data[5] == 1 else ">", "ELF32"
    else:
        print(f"identity=invalid EI_CLASS={elf_class}")
        return

    print(f"identity={prefix} ei_data={data[5]} ehdr_size={ehsize}")
    fields = FIELD_RANGES[ehsize]
    print(f"ehdr_complete={'yes' if size >= ehsize else 'no'}")
    print(f"available_fields={available_fields(size, fields)}")

    if size < ehsize:
        print("table_ranges=unavailable until the complete Ehdr is present")
        return

    if prefix == "ELF64":
        fmt = endian + "HHIQQQIHHHHHH"
    else:
        fmt = endian + "HHIIIIIHHHHHH"
    values = struct.unpack_from(fmt, data, 16)
    keys = [
        "e_type", "e_machine", "e_version", "e_entry", "e_phoff", "e_shoff",
        "e_flags", "e_ehsize", "e_phentsize", "e_phnum", "e_shentsize",
        "e_shnum", "e_shstrndx",
    ]
    h = dict(zip(keys, values))
    print(
        "header="
        f"e_type={h['e_type']} e_machine={h['e_machine']} "
        f"e_entry=0x{h['e_entry']:x} e_phoff={h['e_phoff']} "
        f"e_shoff={h['e_shoff']}"
    )
    print(
        "table_counts="
        f"e_phentsize={h['e_phentsize']} e_phnum={h['e_phnum']} "
        f"e_shentsize={h['e_shentsize']} e_shnum={h['e_shnum']} "
        f"e_shstrndx={h['e_shstrndx']}"
    )

    # The ordinary sample has no extended numbering. Do not apply these formulas
    # to e_phnum=0xffff or e_shnum=0 with a nonzero e_shoff without extension parsing.
    for label, off, entsize, count in (
        ("PHT", h["e_phoff"], h["e_phentsize"], h["e_phnum"]),
        ("SHT", h["e_shoff"], h["e_shentsize"], h["e_shnum"]),
    ):
        if count == 0:
            print(f"{label}: count=0 or extended-numbering case; range not inferred")
            continue
        end = off + entsize * count
        if off == 0 or end > size:
            missing = max(0, end - max(off, size))
            print(f"{label}: declared=[{off},{end}) status=out-of-file missing_from_first_missing_byte={missing}")
        else:
            print(f"{label}: declared=[{off},{end}) status=fully-present")


if __name__ == "__main__":
    main()
