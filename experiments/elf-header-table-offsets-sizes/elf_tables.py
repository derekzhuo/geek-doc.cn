#!/usr/bin/env python3
"""Read ELF header table offsets and independently calculate table ranges."""

import argparse
import hashlib
import json
import struct
from pathlib import Path

PN_XNUM = 0xFFFF
SHN_LORESERVE = 0xFF00
SHN_XINDEX = 0xFFFF

EH_FIELDS = {
    64: {
        "e_type": (16, "H"),
        "e_machine": (18, "H"),
        "e_version": (20, "I"),
        "e_entry": (24, "Q"),
        "e_phoff": (32, "Q"),
        "e_shoff": (40, "Q"),
        "e_flags": (48, "I"),
        "e_ehsize": (52, "H"),
        "e_phentsize": (54, "H"),
        "e_phnum": (56, "H"),
        "e_shentsize": (58, "H"),
        "e_shnum": (60, "H"),
        "e_shstrndx": (62, "H"),
    },
    32: {
        "e_type": (16, "H"),
        "e_machine": (18, "H"),
        "e_version": (20, "I"),
        "e_entry": (24, "I"),
        "e_phoff": (28, "I"),
        "e_shoff": (32, "I"),
        "e_flags": (36, "I"),
        "e_ehsize": (40, "H"),
        "e_phentsize": (42, "H"),
        "e_phnum": (44, "H"),
        "e_shentsize": (46, "H"),
        "e_shnum": (48, "H"),
        "e_shstrndx": (50, "H"),
    },
}

PH_FIELDS = {
    64: ("IIQQQQQQ", ("p_type", "p_flags", "p_offset", "p_vaddr", "p_paddr",
                      "p_filesz", "p_memsz", "p_align")),
    32: ("IIIIIIII", ("p_type", "p_offset", "p_vaddr", "p_paddr",
                      "p_filesz", "p_memsz", "p_flags", "p_align")),
}

SH_FIELDS = {
    64: ("IIQQQQIIQQ", ("sh_name", "sh_type", "sh_flags", "sh_addr",
                        "sh_offset", "sh_size", "sh_link", "sh_info",
                        "sh_addralign", "sh_entsize")),
    32: ("IIIIIIIIII", ("sh_name", "sh_type", "sh_flags", "sh_addr",
                        "sh_offset", "sh_size", "sh_link", "sh_info",
                        "sh_addralign", "sh_entsize")),
}

PT_NAMES = {
    0: "PT_NULL", 1: "PT_LOAD", 2: "PT_DYNAMIC", 3: "PT_INTERP",
    4: "PT_NOTE", 5: "PT_SHLIB", 6: "PT_PHDR", 7: "PT_TLS",
    0x6474E550: "PT_GNU_EH_FRAME", 0x6474E551: "PT_GNU_STACK",
    0x6474E552: "PT_GNU_RELRO", 0x6474E553: "PT_GNU_PROPERTY",
}

SHT_NAMES = {
    0: "SHT_NULL", 1: "SHT_PROGBITS", 2: "SHT_SYMTAB", 3: "SHT_STRTAB",
    4: "SHT_RELA", 5: "SHT_HASH", 6: "SHT_DYNAMIC", 7: "SHT_NOTE",
    8: "SHT_NOBITS", 9: "SHT_REL", 10: "SHT_SHLIB", 11: "SHT_DYNSYM",
    14: "SHT_INIT_ARRAY", 15: "SHT_FINI_ARRAY", 16: "SHT_PREINIT_ARRAY",
    17: "SHT_GROUP", 18: "SHT_SYMTAB_SHNDX",
}


class ELFError(RuntimeError):
    pass


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def parse_elf(path):
    path = Path(path)
    file_size = path.stat().st_size
    with path.open("rb") as stream:
        ident = stream.read(16)
        if len(ident) != 16 or ident[:4] != b"\x7fELF":
            raise ELFError("not an ELF file")
        if ident[4] not in (1, 2):
            raise ELFError(f"unsupported EI_CLASS={ident[4]}")
        if ident[5] not in (1, 2):
            raise ELFError(f"unsupported EI_DATA={ident[5]}")
        bits = 32 if ident[4] == 1 else 64
        endian = "<" if ident[5] == 1 else ">"
        expected_ehsize = 52 if bits == 32 else 64

        def read_at(offset, size):
            if offset < 0 or offset + size > file_size:
                raise ELFError(
                    f"read range [{offset}, {offset + size}) exceeds file size {file_size}"
                )
            stream.seek(offset)
            data = stream.read(size)
            if len(data) != size:
                raise ELFError(f"short read at file offset {offset}")
            return data

        header = {}
        for name, (offset, fmt) in EH_FIELDS[bits].items():
            header[name] = struct.unpack(endian + fmt, read_at(offset, struct.calcsize(fmt)))[0]

        result = {
            "path": path.name,
            "file_size": file_size,
            "sha256": sha256_file(path),
            "class": f"ELF{bits}",
            "endian": "little" if endian == "<" else "big",
            "expected_ehsize": expected_ehsize,
            "header": header,
            "checks": [],
        }

        def check(condition, message):
            result["checks"].append({"ok": bool(condition), "message": message})

        check(header["e_ehsize"] == expected_ehsize,
              f"e_ehsize={header['e_ehsize']}, expected {expected_ehsize}")

        sh0 = None
        if header["e_shoff"] and header["e_shentsize"]:
            fmt, fields = SH_FIELDS[bits]
            size = struct.calcsize(endian + fmt)
            if header["e_shentsize"] < size:
                raise ELFError(f"e_shentsize={header['e_shentsize']} < minimum {size}")
            raw = read_at(header["e_shoff"], size)
            sh0 = dict(zip(fields, struct.unpack(endian + fmt, raw)))

        phnum = header["e_phnum"]
        phnum_source = "e_phnum"
        if phnum == PN_XNUM:
            if sh0 is None:
                raise ELFError("PN_XNUM requires section header 0, but no section table is readable")
            phnum = sh0["sh_info"]
            phnum_source = "sh_info of section 0"

        shnum = header["e_shnum"]
        shnum_source = "e_shnum"
        if shnum == 0 and header["e_shoff"]:
            if sh0 is None:
                raise ELFError("e_shnum=0 with e_shoff!=0 requires section header 0")
            shnum = sh0["sh_size"]
            shnum_source = "sh_size of section 0"

        shstrndx = header["e_shstrndx"]
        shstr_source = "e_shstrndx"
        if shstrndx == SHN_XINDEX:
            if sh0 is None:
                raise ELFError("SHN_XINDEX requires section header 0")
            shstrndx = sh0["sh_link"]
            shstr_source = "sh_link of section 0"

        result["resolved"] = {
            "e_phnum": phnum,
            "phnum_source": phnum_source,
            "e_shnum": shnum,
            "shnum_source": shnum_source,
            "e_shstrndx": shstrndx,
            "shstrndx_source": shstr_source,
        }

        def table_range(offset, entry_size, count):
            if count == 0:
                return {"offset": offset, "entry_size": entry_size, "count": 0,
                        "bytes": 0, "end": offset}
            size = entry_size * count
            end = offset + size
            if offset == 0:
                raise ELFError("nonempty table has e_phoff/e_shoff=0")
            check(end <= file_size, f"table range [{offset}, {end}) is inside file size {file_size}")
            return {"offset": offset, "entry_size": entry_size, "count": count,
                    "bytes": size, "end": end}

        result["program_table"] = table_range(
            header["e_phoff"], header["e_phentsize"], phnum)
        result["section_table"] = table_range(
            header["e_shoff"], header["e_shentsize"], shnum)

        expected_phentsize = struct.calcsize(endian + PH_FIELDS[bits][0])
        expected_shentsize = struct.calcsize(endian + SH_FIELDS[bits][0])
        if phnum:
            check(header["e_phentsize"] == expected_phentsize,
                  f"e_phentsize={header['e_phentsize']}, expected {expected_phentsize}")
        if shnum:
            check(header["e_shentsize"] == expected_shentsize,
                  f"e_shentsize={header['e_shentsize']}, expected {expected_shentsize}")
        if phnum >= PN_XNUM:
            check(header["e_phnum"] == PN_XNUM,
                  "program header count at extension boundary uses PN_XNUM")
        if shnum >= SHN_LORESERVE:
            check(header["e_shnum"] == 0,
                  "section count at reserved-index boundary uses e_shnum=0")
        if shstrndx >= SHN_LORESERVE:
            check(header["e_shstrndx"] == SHN_XINDEX,
                  "section-name string index at reserved boundary uses SHN_XINDEX")

        ph_fmt, ph_fields = PH_FIELDS[bits]
        ph_struct_size = struct.calcsize(endian + ph_fmt)
        program_headers = []
        for index in range(phnum):
            offset = header["e_phoff"] + index * header["e_phentsize"]
            raw = read_at(offset, ph_struct_size)
            item = dict(zip(ph_fields, struct.unpack(endian + ph_fmt, raw)))
            item["index"] = index
            program_headers.append(item)

        sh_fmt, sh_fields = SH_FIELDS[bits]
        sh_struct_size = struct.calcsize(endian + sh_fmt)
        sections = []
        for index in range(shnum):
            offset = header["e_shoff"] + index * header["e_shentsize"]
            raw = read_at(offset, sh_struct_size)
            item = dict(zip(sh_fields, struct.unpack(endian + sh_fmt, raw)))
            item["index"] = index
            sections.append(item)

        shstrtab = None
        section_names = {}
        if shnum and shstrndx < shnum:
            shstrtab = sections[shstrndx]
            if shstrtab["sh_type"] != 3:
                check(False, f"section {shstrndx} referenced by e_shstrndx is not SHT_STRTAB")
            if shstrtab["sh_type"] != 8:
                start = shstrtab["sh_offset"]
                size = shstrtab["sh_size"]
                check(start + size <= file_size,
                      f".shstrtab range [{start}, {start + size}) is inside file")
                strings = read_at(start, size)
                for section in sections:
                    name_offset = section["sh_name"]
                    if name_offset >= len(strings):
                        section_names[section["index"]] = "<bad-name-offset>"
                        continue
                    end = strings.find(b"\0", name_offset)
                    if end < 0:
                        end = len(strings)
                    section_names[section["index"]] = strings[name_offset:end].decode(
                        "utf-8", errors="replace")
                    section["name"] = section_names[section["index"]]
        elif shnum:
            check(False, f"resolved e_shstrndx={shstrndx} is outside section count {shnum}")

        result["shstrtab"] = shstrtab
        result["selected_program_headers"] = select_program_headers(program_headers)
        result["selected_sections"] = select_sections(sections, section_names, shstrndx)
        return result


def select_program_headers(items):
    if len(items) <= 16:
        return items
    selected = items[:3]
    selected.extend(item for item in items if item["p_type"] == 1)
    if len(selected) > 16:
        selected = selected[:16]
    selected.append(items[-1])
    return selected


def select_sections(items, names, shstrndx):
    wanted_names = {".text", ".rodata", ".data", ".bss", ".symtab", ".strtab",
                     ".shstrtab", ".dynsym", ".dynstr", ".dynamic", ".rela.plt"}
    selected = []
    seen = set()

    def add(item):
        if item["index"] not in seen:
            seen.add(item["index"])
            selected.append(item)

    if items:
        add(items[0])
        if len(items) > 1:
            add(items[1])
    for item in items:
        if names.get(item["index"]) in wanted_names or item["index"] == shstrndx:
            add(item)
    if len(items) > 2 and len(selected) < 12:
        add(items[-1])
    return selected[:16]


def type_name(mapping, value):
    return mapping.get(value, f"0x{value:x}")


def print_text(info):
    h = info["header"]
    r = info["resolved"]
    print(f"file_size={info['file_size']} bytes")
    print(f"sha256={info['sha256']}")
    print(f"class={info['class']} data={info['endian']} expected_ehsize={info['expected_ehsize']}")
    print("raw_ehdr=" + json.dumps(h, sort_keys=True))
    print("resolved_counts=" + json.dumps(r, ensure_ascii=False, sort_keys=True))
    for label, key in (("program", "program_table"), ("section", "section_table")):
        table = info[key]
        print(f"{label}_table: offset={table['offset']} (0x{table['offset']:x}) "
              f"entry_size={table['entry_size']} count={table['count']} "
              f"bytes={table['bytes']} end={table['end']} (0x{table['end']:x})")
    shstr = info["shstrtab"]
    if shstr is None:
        print("shstrtab=<none>")
    else:
        print(f"shstrtab: index={shstr['index']} offset={shstr['sh_offset']} "
              f"size={shstr['sh_size']} type={type_name(SHT_NAMES, shstr['sh_type'])}")

    print("selected_program_headers:")
    for item in info["selected_program_headers"]:
        print(f"  [{item['index']}] {type_name(PT_NAMES, item['p_type'])} "
              f"offset={item['p_offset']} filesz={item['p_filesz']} "
              f"vaddr=0x{item['p_vaddr']:x}")
    print("selected_sections:")
    for item in info["selected_sections"]:
        print(f"  [{item['index']}] {type_name(SHT_NAMES, item['sh_type'])} "
              f"name_offset={item['sh_name']} offset={item['sh_offset']} "
              f"size={item['sh_size']} link={item['sh_link']} info={item['sh_info']}")
    failed = [check for check in info["checks"] if not check["ok"]]
    for check in info["checks"]:
        print(f"{'PASS' if check['ok'] else 'FAIL'}: {check['message']}")
    if failed:
        raise ELFError(f"{len(failed)} validation checks failed")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("elf")
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--json-output")
    args = parser.parse_args()
    info = parse_elf(args.elf)
    if args.json_output:
        Path(args.json_output).write_text(
            json.dumps(info, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    if args.json:
        print(json.dumps(info, ensure_ascii=False, indent=2))
    else:
        print_text(info)


if __name__ == "__main__":
    try:
        main()
    except ELFError as exc:
        raise SystemExit(f"ERROR: {exc}")
