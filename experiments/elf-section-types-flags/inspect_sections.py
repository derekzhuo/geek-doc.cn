#!/usr/bin/env python3
"""Inspect selected ELF64 little-endian sections and their LOAD segments."""

import struct
import subprocess
import sys

EHDR_FMT = "<16sHHIQQQIHHHHHH"
SHDR_FMT = "<IIQQQQIIQQ"
PHDR_FMT = "<IIQQQQQQ"
EHDR_SIZE = struct.calcsize(EHDR_FMT)
SHDR_SIZE = struct.calcsize(SHDR_FMT)
PHDR_SIZE = struct.calcsize(PHDR_FMT)

SHT_NAMES = {
    0: "NULL",
    1: "PROGBITS",
    2: "SYMTAB",
    3: "STRTAB",
    4: "RELA",
    5: "HASH",
    6: "DYNAMIC",
    7: "NOTE",
    8: "NOBITS",
    9: "REL",
    11: "DYNSYM",
    14: "INIT_ARRAY",
    15: "FINI_ARRAY",
}

PT_LOAD = 1
PT_GNU_RELRO = 0x6474E552
SHF_WRITE = 0x1
SHF_ALLOC = 0x2
SHF_EXECINSTR = 0x4
SHF_INFO_LINK = 0x40

SELECTED = (
    ".text", ".rodata", ".data", ".bss", ".comment",
    ".symtab", ".strtab", ".shstrtab",
    ".dynsym", ".dynstr", ".rela.dyn", ".rela.plt", ".dynamic",
)


def c_string(buf, offset):
    end = buf.find(b"\0", offset)
    if end < 0:
        raise ValueError("unterminated string")
    return buf[offset:end].decode("utf-8", errors="replace")


def slice_range(data, offset, size, label):
    if offset > len(data) or offset + size > len(data):
        raise ValueError(f"{label} file range exceeds EOF")
    return data[offset:offset + size]


def flag_text(flags):
    text = ""
    text += "W" if flags & SHF_WRITE else ""
    text += "A" if flags & SHF_ALLOC else ""
    text += "X" if flags & SHF_EXECINSTR else ""
    text += "I" if flags & SHF_INFO_LINK else ""
    return text or "-"


def segment_flags(flags):
    return ("R" if flags & 4 else "") + ("W" if flags & 2 else "") + ("E" if flags & 1 else "")


def main(path):
    with open(path, "rb") as stream:
        data = stream.read()

    ident, _, _, _, _, phoff, shoff, _, _, phentsize, phnum, shentsize, shnum, shstrndx = struct.unpack(
        EHDR_FMT, slice_range(data, 0, EHDR_SIZE, "ELF header")
    )
    if ident[:4] != b"\x7fELF" or ident[4] != 2 or ident[5] != 1:
        raise ValueError("only ELF64 little-endian samples are supported")
    if not shnum or shstrndx == 0xFFFF or shentsize != SHDR_SIZE:
        raise ValueError("unsupported extended section numbering or section-header size")
    if phentsize != PHDR_SIZE:
        raise ValueError(f"unexpected program-header size {phentsize}")

    sections = []
    for index in range(shnum):
        offset = shoff + index * shentsize
        fields = struct.unpack(SHDR_FMT, slice_range(data, offset, shentsize, f"section {index}"))
        item = dict(zip(
            ("name_off", "type", "flags", "addr", "offset", "size",
             "link", "info", "align", "entsize"), fields
        ))
        item["index"] = index
        sections.append(item)

    shstr = sections[shstrndx]
    names_data = slice_range(data, shstr["offset"], shstr["size"], ".shstrtab")
    for section in sections:
        section["name"] = c_string(names_data, section["name_off"])
        if section["type"] != 8 and section["size"]:
            slice_range(data, section["offset"], section["size"], section["name"])

    by_name = {section["name"]: section for section in sections}

    segments = []
    for index in range(phnum):
        offset = phoff + index * phentsize
        fields = struct.unpack(PHDR_FMT, slice_range(data, offset, phentsize, f"program header {index}"))
        item = dict(zip(
            ("type", "flags", "offset", "vaddr", "paddr", "filesz", "memsz", "align"), fields
        ))
        item["index"] = index
        segments.append(item)

    loads = [segment for segment in segments if segment["type"] == PT_LOAD]
    relros = [segment for segment in segments if segment["type"] == PT_GNU_RELRO]

    print(f"file_size={len(data)} shnum={shnum} phnum={phnum}")
    print("name\tnr\ttype\ttype_id\tflags\taddr\toff\tsize\tfile_bytes\tload")
    for name in SELECTED:
        if name not in by_name:
            print(f"{name}\tMISSING")
            continue
        section = by_name[name]
        file_bytes = 0 if section["type"] == SHT_NAMES.get("NOBITS", 8) else section["size"]
        load_name = "-"
        if section["flags"] & SHF_ALLOC:
            end = section["addr"] + section["size"]
            for load in loads:
                if load["vaddr"] <= section["addr"] and end <= load["vaddr"] + load["memsz"]:
                    load_name = f"LOAD[{load['index']}] {segment_flags(load['flags'])}"
                    break
            if load_name == "-":
                raise AssertionError(f"A section {name} is not fully contained in a PT_LOAD")
        else:
            load_name = "no-A; sh_addr not used for mapping"

        type_name = SHT_NAMES.get(section["type"], f"UNKNOWN_{section['type']}")
        print(
            f"{name}\t{section['index']}\t{type_name}\t{section['type']}\t"
            f"{flag_text(section['flags'])}\t{section['addr']:#x}\t"
            f"{section['offset']:#x}\t{section['size']:#x}\t{file_bytes:#x}\t{load_name}"
        )

    print("\nPT_LOAD file/memory ranges:")
    for load in loads:
        print(
            f"LOAD[{load['index']}] flags={segment_flags(load['flags'])} "
            f"off={load['offset']:#x} vaddr={load['vaddr']:#x} "
            f"filesz={load['filesz']:#x} memsz={load['memsz']:#x} "
            f"zero_fill={load['memsz'] - load['filesz']:#x}"
        )

    dynamic = by_name[".dynamic"]
    in_relro = any(
        relro["vaddr"] <= dynamic["addr"]
        and dynamic["addr"] + dynamic["size"] <= relro["vaddr"] + relro["memsz"]
        for relro in relros
    )
    print(f".dynamic in PT_GNU_RELRO={str(in_relro).lower()} "
          "(W is a section attribute; loader/runtime permissions need program headers and maps)")

    calculated_text = sum(
        section["size"] for section in sections
        if section["flags"] & SHF_ALLOC and not section["flags"] & SHF_WRITE
        and section["type"] != 8
    )
    calculated_data = sum(
        section["size"] for section in sections
        if section["flags"] & SHF_ALLOC and section["flags"] & SHF_WRITE
        and section["type"] != 8
    )
    calculated_bss = sum(
        section["size"] for section in sections
        if section["flags"] & SHF_ALLOC and section["type"] == 8
    )
    size_lines = [line for line in subprocess.check_output(["size", path], text=True).splitlines() if line.strip()]
    size_text, size_data, size_bss = (int(value) for value in size_lines[-1].split()[:3])
    print(
        f"size_reconcile text={calculated_text}/{size_text} "
        f"data={calculated_data}/{size_data} bss={calculated_bss}/{size_bss} "
        "(calculated/GNU size)"
    )
    assert (calculated_text, calculated_data, calculated_bss) == (size_text, size_data, size_bss)

    text = by_name[".text"]
    rodata = by_name[".rodata"]
    data = by_name[".data"]
    bss = by_name[".bss"]
    comment = by_name[".comment"]
    symtab = by_name[".symtab"]
    strtab = by_name[".strtab"]
    dynstr = by_name[".dynstr"]
    rela_dyn = by_name[".rela.dyn"]

    assert text["type"] == 1 and text["flags"] & SHF_ALLOC and text["flags"] & SHF_EXECINSTR
    assert rodata["type"] == 1 and rodata["flags"] & SHF_ALLOC
    assert not (rodata["flags"] & (SHF_WRITE | SHF_EXECINSTR))
    assert data["type"] == 1 and data["flags"] & SHF_ALLOC and data["flags"] & SHF_WRITE
    assert bss["type"] == 8 and bss["flags"] & SHF_ALLOC and bss["flags"] & SHF_WRITE
    assert bss["size"] >= 256 * 1024
    assert comment["type"] == 1 and not comment["flags"] & SHF_ALLOC
    assert symtab["type"] == 2 and not symtab["flags"] & SHF_ALLOC
    assert strtab["type"] == 3 and not strtab["flags"] & SHF_ALLOC
    assert dynstr["type"] == 3 and dynstr["flags"] & SHF_ALLOC
    assert rela_dyn["type"] == 4 and rela_dyn["flags"] & SHF_ALLOC
    assert in_relro
    print("section_type_flag_assertions=PASS")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: inspect_sections.py <elf64-little-endian-file>")
    main(sys.argv[1])
