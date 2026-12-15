#!/usr/bin/env python3
"""Construct a static-only ELF64 file at both 16-bit table-count boundaries."""

import struct
import sys
from pathlib import Path

PN_XNUM = 0xFFFF
SHN_LORESERVE = 0xFF00
SHN_XINDEX = 0xFFFF

EH_FORMAT = "<16sHHIQQQIHHHHHH"
PH_FORMAT = "<IIQQQQQQ"
SH_FORMAT = "<IIQQQQIIQQ"


def main():
    if len(sys.argv) != 2:
        raise SystemExit(f"usage: {sys.argv[0]} OUTPUT")

    phnum = PN_XNUM
    shnum = SHN_LORESERVE + 1
    shstrndx = shnum - 1
    assert shstrndx >= SHN_LORESERVE

    ident = b"\x7fELF" + bytes((2, 1, 1, 0)) + bytes(8)
    ehsize = struct.calcsize(EH_FORMAT)
    phentsize = struct.calcsize(PH_FORMAT)
    shentsize = struct.calcsize(SH_FORMAT)
    assert ehsize == 64 and phentsize == 56 and shentsize == 64

    strings = b"\0.shstrtab\0"
    shstr_offset = ehsize
    phoff = 128
    assert phoff >= shstr_offset + len(strings)
    shoff = phoff + phnum * phentsize
    assert shoff % 8 == 0

    header = struct.pack(
        EH_FORMAT,
        ident,
        1,             # e_type: ET_REL; this synthetic file is never executed
        62,            # e_machine: EM_X86_64
        1,             # e_version
        0,             # e_entry
        phoff,         # e_phoff
        shoff,         # e_shoff
        0,             # e_flags
        ehsize,
        phentsize,
        PN_XNUM,       # e_phnum; actual count is sh_info of section 0
        shentsize,
        0,             # e_shnum; actual count is sh_size of section 0
        SHN_XINDEX,    # e_shstrndx; actual index is sh_link of section 0
    )

    phnull = struct.pack(PH_FORMAT, 0, 0, 0, 0, 0, 0, 0, 0)
    phdrs = phnull * phnum

    sections = []
    for index in range(shnum):
        if index == 0:
            # Only the extension fields in section 0 are nonzero.
            item = (0, 0, 0, 0, 0, shnum, shstrndx, phnum, 0, 0)
        elif index == shstrndx:
            item = (1, 3, 0, 0, shstr_offset, len(strings), 0, 0, 1, 0)
        else:
            item = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        sections.append(struct.pack(SH_FORMAT, *item))

    output = Path(sys.argv[1])
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("wb") as stream:
        stream.write(header)
        stream.seek(shstr_offset)
        stream.write(strings)
        stream.seek(phoff)
        stream.write(phdrs)
        stream.seek(shoff)
        stream.write(b"".join(sections))

    print(f"wrote {output}")
    print(f"e_phoff={phoff} e_phnum=PN_XNUM actual={phnum}")
    print(f"e_shoff={shoff} e_shnum=0 actual={shnum}")
    print(f"e_shstrndx=SHN_XINDEX actual={shstrndx}")
    print(f"file_size={output.stat().st_size}")
    print("synthetic static-analysis sample only; do not execute")


if __name__ == "__main__":
    main()
