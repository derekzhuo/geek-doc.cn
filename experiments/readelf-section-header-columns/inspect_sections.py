#!/usr/bin/env python3
"""Read selected ELF64 little-endian section fields without executing the file."""

import struct
import sys

SHDR_FMT = "<IIQQQQIIQQ"
SHDR_SIZE = struct.calcsize(SHDR_FMT)
EHDR_FMT = "<16sHHIQQQIHHHHHH"
SYM_FMT = "<IBBHQQ"
SYM_SIZE = struct.calcsize(SYM_FMT)
RELA_FMT = "<QQq"
RELA_SIZE = struct.calcsize(RELA_FMT)

SHT_SYMTAB = 2
SHT_STRTAB = 3
SHT_RELA = 4
SHT_DYNSYM = 11
STB_LOCAL = 0
R_X86_64_JUMP_SLOT = 7


def c_string(buf, offset):
    end = buf.find(b"\0", offset)
    if end < 0:
        raise ValueError("unterminated string table entry")
    return buf[offset:end].decode("utf-8", errors="replace")


def checked_slice(data, offset, size, what):
    end = offset + size
    if offset > len(data) or end > len(data):
        raise ValueError(f"{what} range [{offset:#x}, {end:#x}) exceeds file size {len(data):#x}")
    return data[offset:end]


def main(path):
    data = open(path, "rb").read()
    ehdr_size = struct.calcsize(EHDR_FMT)
    ident, _, _, _, _, _, shoff, _, _, _, _, shentsize, shnum, shstrndx = struct.unpack(
        EHDR_FMT, checked_slice(data, 0, ehdr_size, "ELF header")
    )
    if ident[:4] != b"\x7fELF" or ident[4] != 2 or ident[5] != 1:
        raise ValueError("this helper accepts ELF64 little-endian files only")
    if shnum == 0 or shstrndx == 0xFFFF or shentsize != SHDR_SIZE:
        raise ValueError("extended section numbering or unsupported section header size")

    shdrs = []
    for index in range(shnum):
        offset = shoff + index * shentsize
        raw = checked_slice(data, offset, shentsize, f"section header {index}")
        fields = struct.unpack(SHDR_FMT, raw[:SHDR_SIZE])
        shdrs.append(dict(zip(
            ("name_off", "type", "flags", "addr", "offset", "size",
             "link", "info", "align", "entsize"), fields
        )))

    shstr = checked_slice(
        data, shdrs[shstrndx]["offset"], shdrs[shstrndx]["size"], "section name string table"
    )
    for index, shdr in enumerate(shdrs):
        shdr["index"] = index
        shdr["name"] = c_string(shstr, shdr["name_off"])

    by_name = {shdr["name"]: shdr for shdr in shdrs}
    print(f"file_size={len(data)} e_shoff={shoff:#x} e_shentsize={shentsize} "
          f"e_shnum={shnum} e_shstrndx={shstrndx}")
    print("name\tnr\ttype\tflags\taddr\toff\tsize\tES\tsize/ES\tLk\tInf\tAl")

    for name in (".text", ".symtab", ".rela.plt"):
        shdr = by_name[name]
        count = shdr["size"] // shdr["entsize"] if shdr["entsize"] else "-"
        print(
            f"{name}\t{shdr['index']}\t{shdr['type']}\t{shdr['flags']:#x}\t"
            f"{shdr['addr']:#x}\t{shdr['offset']:#x}\t{shdr['size']:#x}\t"
            f"{shdr['entsize']:#x}\t{count}\t{shdr['link']}\t{shdr['info']}\t"
            f"{shdr['align']}"
        )
        checked_slice(data, shdr["offset"], shdr["size"], name)

    text = by_name[".text"]
    text_bytes = checked_slice(data, text["offset"], min(text["size"], 16), ".text prefix")
    print(f".text file_prefix={text_bytes.hex()} addr_minus_off={text['addr'] - text['offset']:#x}")
    print("note: addr_minus_off is a property of this layout, not a universal formula")

    symtab = by_name[".symtab"]
    strtab = shdrs[symtab["link"]]
    if strtab["type"] != SHT_STRTAB:
        raise ValueError(".symtab sh_link does not point to a string table")
    strings = checked_slice(data, strtab["offset"], strtab["size"], ".strtab")
    symbols = checked_slice(data, symtab["offset"], symtab["size"], ".symtab")

    def symbol(index):
        offset = index * SYM_SIZE
        name_off, info, other, shndx, value, size = struct.unpack(
            SYM_FMT, symbols[offset:offset + SYM_SIZE]
        )
        return {
            "name": c_string(strings, name_off), "bind": info >> 4,
            "type": info & 0xF, "shndx": shndx, "value": value, "size": size
        }

    first_nonlocal = symtab["info"]
    last_local = symbol(first_nonlocal - 1)
    first_global = symbol(first_nonlocal)
    print(f".symtab Lk={symtab['link']} -> {strtab['name']}; "
          f"symbol_count={symtab['size'] // SYM_SIZE}; "
          f"Inf={first_nonlocal} = first index after the local-symbol run")
    print(f"  symbol[{first_nonlocal - 1}] name={last_local['name']!r} "
          f"bind={last_local['bind']} (0 means LOCAL)")
    print(f"  symbol[{first_nonlocal}] name={first_global['name']!r} "
          f"bind={first_global['bind']} value={first_global['value']:#x} "
          f"size={first_global['size']}")

    rela = by_name[".rela.plt"]
    dynsym = shdrs[rela["link"]]
    if dynsym["type"] != SHT_DYNSYM:
        raise ValueError(".rela.plt sh_link does not point to .dynsym")
    dynstr = shdrs[dynsym["link"]]
    dynstrings = checked_slice(data, dynstr["offset"], dynstr["size"], ".dynstr")
    dynsyms = checked_slice(data, dynsym["offset"], dynsym["size"], ".dynsym")
    relas = checked_slice(data, rela["offset"], rela["size"], ".rela.plt")
    target = shdrs[rela["info"]] if rela["info"] < len(shdrs) else None
    print(f".rela.plt Lk={rela['link']} -> {dynsym['name']}; "
          f"Inf={rela['info']} -> {target['name'] if target else 'invalid'}; "
          f"relocation_count={rela['size'] // RELA_SIZE}")

    for index in range(rela["size"] // RELA_SIZE):
        offset = index * RELA_SIZE
        r_offset, r_info, addend = struct.unpack(RELA_FMT, relas[offset:offset + RELA_SIZE])
        sym_index = r_info >> 32
        r_type = r_info & 0xFFFFFFFF
        sym_offset = sym_index * SYM_SIZE
        st_name = struct.unpack_from("<I", dynsyms, sym_offset)[0]
        symbol_name = c_string(dynstrings, st_name)
        type_name = "R_X86_64_JUMP_SLOT" if r_type == R_X86_64_JUMP_SLOT else str(r_type)
        print(f"  rela[{index}] offset={r_offset:#x} sym={sym_index}:{symbol_name} "
              f"type={type_name} addend={addend}")

    print(f"misread_check: .symtab Address=0 but Off={symtab['offset']:#x}; "
          "address zero does not locate its bytes at file offset zero")
    if text["addr"] > len(data):
        print(f"misread_check: .text Address={text['addr']:#x} used as Off would exceed "
              f"file_size={len(data)}; use Off={text['offset']:#x}")

    print("section_range_checks=PASS")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: inspect_sections.py <elf64-little-endian-file>")
    main(sys.argv[1])
