#!/usr/bin/env python3
"""Collect ELF64 PT_LOAD metadata for the three traced user programs."""

import json
import struct
import sys
from pathlib import Path

PAGE = 4096


def read_elf(path):
    data = path.read_bytes()
    if data[:4] != b"\x7fELF" or data[4] != 2 or data[5] != 1:
        raise ValueError(f"{path}: not a little-endian ELF64 file")
    entry = struct.unpack_from("<Q", data, 0x18)[0]
    phoff = struct.unpack_from("<Q", data, 0x20)[0]
    phentsize, phnum = struct.unpack_from("<HH", data, 0x36)
    loads = []
    for index in range(phnum):
        offset = phoff + index * phentsize
        p_type, p_flags, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_align = (
            struct.unpack_from("<IIQQQQQQ", data, offset)
        )
        if p_type != 1:
            continue
        if p_vaddr % PAGE:
            raise ValueError(f"{path}: unaligned PT_LOAD vaddr {p_vaddr:#x}")
        loads.append({
            "flags": p_flags,
            "offset": p_offset,
            "vaddr": p_vaddr,
            "filesz": p_filesz,
            "memsz": p_memsz,
            "align": p_align,
        })
    end = max(item["vaddr"] + item["memsz"] for item in loads)
    first = next((item for item in loads if item["vaddr"] == 0), None)
    initial_word = None
    if first is not None and first["filesz"] >= 4:
        initial_word = struct.unpack_from("<I", data, first["offset"])[0]
    return {
        "path": path.name,
        "entry": entry,
        "loads": loads,
        "max_end": end,
        "data_bss_end": end,
        "va0_initial_word": initial_word,
    }


def main():
    if len(sys.argv) < 4:
        print(f"usage: {sys.argv[0]} XV6_ROOT OUTPUT_JSON PROGRAM...", file=sys.stderr)
        return 2
    root = Path(sys.argv[1])
    output = Path(sys.argv[2])
    programs = sys.argv[3:]
    result = {"page_size": PAGE, "programs": {}}
    for name in programs:
        path = root / "user" / f"_{name}"
        result["programs"][name] = read_elf(path)
    output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
