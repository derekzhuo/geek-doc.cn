#!/usr/bin/env python3
"""Print raw e_flags and numeric relocation types for little-endian ELF samples."""

import struct
import sys

MACHINES = {40: "ARM", 62: "X86-64", 183: "AArch64", 243: "RISC-V"}
SHT_REL = 9
SHT_RELA = 4


def read_elf(path):
    with open(path, "rb") as stream:
        data = stream.read()
    if data[:4] != b"\x7fELF":
        raise ValueError(f"{path}: not an ELF file")
    elf_class = data[4]
    if data[5] != 1:
        raise ValueError(f"{path}: this inspector expects little-endian ELF")

    if elf_class == 2:
        e_machine = struct.unpack_from("<H", data, 18)[0]
        e_flags = struct.unpack_from("<I", data, 48)[0]
        e_shoff = struct.unpack_from("<Q", data, 40)[0]
        e_shentsize, e_shnum = struct.unpack_from("<HH", data, 58)
        fmt = "<IIQQQQIIQQ"
        word = 8
    elif elf_class == 1:
        e_machine = struct.unpack_from("<H", data, 18)[0]
        e_flags = struct.unpack_from("<I", data, 36)[0]
        e_shoff = struct.unpack_from("<I", data, 32)[0]
        e_shentsize, e_shnum = struct.unpack_from("<HH", data, 46)
        fmt = "<IIIIIIIIII"
        word = 4
    else:
        raise ValueError(f"{path}: invalid ELF class {elf_class}")

    sections = []
    for index in range(e_shnum):
        offset = e_shoff + index * e_shentsize
        fields = struct.unpack_from(fmt, data, offset)
        sections.append(fields)

    shstrndx = struct.unpack_from("<H", data, 62 if elf_class == 2 else 50)[0]
    strings = data[sections[shstrndx][4]:sections[shstrndx][4] + sections[shstrndx][5]]

    def section_name(index):
        name_offset = sections[index][0]
        end = strings.find(b"\0", name_offset)
        return strings[name_offset:end].decode("ascii", "replace")

    print(f"{path}: class={elf_class} machine={MACHINES.get(e_machine, e_machine)} "
          f"e_machine={e_machine} e_flags=0x{e_flags:x}")

    for index, section in enumerate(sections):
        name, section_type, _, _, offset, size, link, info, _, entsize = section
        if section_type >= 0x70000000:
            print(f"  arch-specific section [{index}] {section_name(index)} "
                  f"type=0x{section_type:x} size={size}")
        if section_type not in (SHT_REL, SHT_RELA):
            continue
        if entsize == 0:
            entsize = 24 if section_type == SHT_RELA and word == 8 else 16 if word == 8 else 12 if section_type == SHT_RELA else 8
        count = size // entsize
        print(f"  {section_name(index)}: entries={count} symtab_index={link}")
        for entry_index in range(count):
            entry_offset = offset + entry_index * entsize
            r_offset = struct.unpack_from("<Q" if word == 8 else "<I", data, entry_offset)[0]
            r_info = struct.unpack_from("<Q" if word == 8 else "<I", data, entry_offset + word)[0]
            if word == 8:
                symbol_index, r_type = r_info >> 32, r_info & 0xffffffff
            else:
                symbol_index, r_type = r_info >> 8, r_info & 0xff
            addend = None
            if section_type == SHT_RELA:
                addend_offset = entry_offset + 2 * word
                addend = struct.unpack_from("<q" if word == 8 else "<i", data, addend_offset)[0]
            print(f"    [{entry_index}] offset=0x{r_offset:x} sym={symbol_index} "
                  f"type={r_type}" + (f" addend={addend}" if addend is not None else ""))


if __name__ == "__main__":
    for item in sys.argv[1:]:
        read_elf(item)
