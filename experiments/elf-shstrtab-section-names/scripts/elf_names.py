#!/usr/bin/env python3
"""Read ELF64 section headers and decode names through .shstrtab.

This parser is intentionally small and read-only. It handles the normal
ELF64 layout used by the experiment, plus the extended e_shnum/e_shstrndx
containers in section header 0.
"""

import argparse
import hashlib
import json
import struct
import sys
from pathlib import Path

EHDR_FMT = "<16sHHIQQQIHHHHHH"
SHDR_FMT = "<IIQQQQIIQQ"
EHDR_SIZE = struct.calcsize(EHDR_FMT)
SHDR_SIZE = struct.calcsize(SHDR_FMT)
SHT_NULL = 0
SHT_STRTAB = 3
SHT_NOBITS = 8
SHN_XINDEX = 0xFFFF

EHDR_NAMES = (
    "e_ident", "e_type", "e_machine", "e_version", "e_entry", "e_phoff",
    "e_shoff", "e_flags", "e_ehsize", "e_phentsize", "e_phnum",
    "e_shentsize", "e_shnum", "e_shstrndx",
)
SHDR_NAMES = (
    "sh_name", "sh_type", "sh_flags", "sh_addr", "sh_offset", "sh_size",
    "sh_link", "sh_info", "sh_addralign", "sh_entsize",
)
SHT_NAMES = {
    0: "SHT_NULL", 1: "SHT_PROGBITS", 2: "SHT_SYMTAB", 3: "SHT_STRTAB",
    4: "SHT_RELA", 5: "SHT_HASH", 6: "SHT_DYNAMIC", 7: "SHT_NOTE",
    8: "SHT_NOBITS", 9: "SHT_REL", 11: "SHT_DYNSYM", 14: "SHT_INIT_ARRAY",
    15: "SHT_FINI_ARRAY", 16: "SHT_PREINIT_ARRAY", 17: "SHT_GROUP",
    18: "SHT_SYMTAB_SHNDX",
}


class ParseError(RuntimeError):
    pass


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def parse_elf64(path):
    path = Path(path)
    data = path.read_bytes()
    if len(data) < EHDR_SIZE:
        raise ParseError(f"file shorter than ELF64 header: {len(data)} bytes")
    if data[:4] != b"\x7fELF":
        raise ParseError("bad ELF magic")
    if data[4] != 2:
        raise ParseError(f"this parser expects ELF64, EI_CLASS={data[4]}")
    if data[5] != 1:
        raise ParseError(f"this parser expects little-endian, EI_DATA={data[5]}")

    values = struct.unpack_from(EHDR_FMT, data, 0)
    ehdr = dict(zip(EHDR_NAMES, values))
    result = {
        "path": path.name,
        "file_size": len(data),
        "sha256": sha256_bytes(data),
        "ehdr": ehdr,
        "sections": [],
        "names": [],
        "errors": [],
    }

    shoff = ehdr["e_shoff"]
    shentsize = ehdr["e_shentsize"]
    shnum = ehdr["e_shnum"]
    shstrndx = ehdr["e_shstrndx"]

    if shoff == 0:
        result["errors"].append("e_shoff=0: no section header table")
        return result
    if shentsize < SHDR_SIZE:
        raise ParseError(f"e_shentsize={shentsize} is smaller than {SHDR_SIZE}")

    if shnum == 0:
        if shoff + SHDR_SIZE > len(data):
            raise ParseError("cannot read section header 0 for extended e_shnum")
        sh0 = dict(zip(SHDR_NAMES, struct.unpack_from(SHDR_FMT, data, shoff)))
        shnum = sh0["sh_size"]
        result["extended_shnum"] = shnum

    if shnum == 0:
        result["errors"].append("resolved e_shnum=0")
        return result
    table_end = shoff + shentsize * shnum
    if table_end > len(data):
        raise ParseError(
            f"section table range [{shoff}, {table_end}) exceeds file size {len(data)}"
        )

    for index in range(shnum):
        offset = shoff + index * shentsize
        values = struct.unpack_from(SHDR_FMT, data, offset)
        section = dict(zip(SHDR_NAMES, values))
        section["index"] = index
        section["shdr_offset"] = offset
        result["sections"].append(section)

    if shstrndx == SHN_XINDEX:
        shstrndx = result["sections"][0]["sh_link"]
        result["extended_shstrndx"] = shstrndx
    result["resolved_shstrndx"] = shstrndx

    if shstrndx >= shnum:
        result["errors"].append(
            f"e_shstrndx={shstrndx} is outside section count {shnum}"
        )
        return result

    shstr = result["sections"][shstrndx]
    result["shstrtab"] = shstr
    if shstr["sh_type"] != SHT_STRTAB:
        result["errors"].append(
            f"section {shstrndx} has sh_type={shstr['sh_type']}, not SHT_STRTAB(3)"
        )
    if shstr["sh_type"] == SHT_NOBITS:
        result["errors"].append("selected string table is SHT_NOBITS")
        return result

    start = shstr["sh_offset"]
    size = shstr["sh_size"]
    end = start + size
    if start > len(data) or end > len(data):
        result["errors"].append(
            f"shstrtab file range [{start}, {end}) exceeds file size {len(data)}"
        )
        return result

    strings = data[start:end]
    result["shstrtab_bytes"] = strings.hex()
    result["shstrtab_first_byte"] = strings[0] if strings else None
    result["shstrtab_last_byte"] = strings[-1] if strings else None

    for section in result["sections"]:
        name_offset = section["sh_name"]
        item = {
            "index": section["index"],
            "sh_name": name_offset,
            "shdr_offset": section["shdr_offset"],
            "sh_type": section["sh_type"],
            "sh_offset": section["sh_offset"],
            "sh_size": section["sh_size"],
        }
        if name_offset >= len(strings):
            item["status"] = "out-of-range"
            item["name"] = None
            item["nul_offset"] = None
        else:
            nul = strings.find(b"\0", name_offset)
            if nul < 0:
                item["status"] = "unterminated"
                item["name"] = strings[name_offset:].decode("utf-8", "replace")
                item["nul_offset"] = None
            else:
                item["status"] = "ok"
                item["name"] = strings[name_offset:nul].decode("utf-8", "replace")
                item["nul_offset"] = nul
        result["names"].append(item)

    return result


def print_report(info, assert_normal=False):
    eh = info["ehdr"]
    print(
        f"file={info['path']} size={info['file_size']} "
        f"sha256={info['sha256']}"
    )
    print(
        f"ehdr: e_shoff={eh['e_shoff']} e_shentsize={eh['e_shentsize']} "
        f"e_shnum={eh['e_shnum']} e_shstrndx={eh['e_shstrndx']}"
    )
    if "resolved_shstrndx" in info:
        print(f"resolved e_shstrndx={info['resolved_shstrndx']}")

    if "shstrtab" in info:
        shstr = info["shstrtab"]
        print(
            f"shstrtab: index={shstr['index']} "
            f"sh_type={SHT_NAMES.get(shstr['sh_type'], hex(shstr['sh_type']))} "
            f"sh_offset={shstr['sh_offset']} sh_size={shstr['sh_size']} "
            f"range=[{shstr['sh_offset']},{shstr['sh_offset'] + shstr['sh_size']})"
        )
        print(
            f"shstrtab boundary: first_byte={info['shstrtab_first_byte']} "
            f"last_byte={info['shstrtab_last_byte']}"
        )

    print("index sh_name nul_at status       name       sh_offset sh_size type")
    for item in info["names"]:
        name = repr(item["name"]) if item["name"] is not None else "<unavailable>"
        nul_at = "-" if item["nul_offset"] is None else str(item["nul_offset"])
        print(
            f"[{item['index']:2d}] {item['sh_name']:7d} {nul_at:>6s} "
            f"{item['status']:<12s} {name:<10s} "
            f"{item['sh_offset']:9d} {item['sh_size']:7d} "
            f"{SHT_NAMES.get(item['sh_type'], hex(item['sh_type']))}"
        )

    for error in info["errors"]:
        print(f"ERROR: {error}")

    if assert_normal:
        failures = []
        expected = {".text", ".symtab", ".shstrtab"}
        by_name = {item["name"]: item for item in info["names"] if item["name"]}
        for name in sorted(expected):
            item = by_name.get(name)
            if item is None:
                failures.append(f"missing expected section name {name}")
                continue
            if item["status"] != "ok":
                failures.append(f"{name}: status={item['status']}")
                continue
            absolute = info["shstrtab"]["sh_offset"] + item["sh_name"]
            raw = bytes.fromhex(info["shstrtab_bytes"])
            end = item["nul_offset"] + 1
            actual = raw[item["sh_name"]:end]
            expected_bytes = name.encode() + b"\0"
            print(
                f"PASS name {name}: section[{item['index']}].sh_name={item['sh_name']} "
                f"file_offset={absolute} bytes={actual.hex()} nul_at={item['nul_offset']}"
            )
            if actual != expected_bytes:
                failures.append(f"{name}: bytes {actual!r} != {expected_bytes!r}")
        if info["shstrtab_first_byte"] != 0:
            failures.append("shstrtab first byte is not 0")
        if info["shstrtab_last_byte"] != 0:
            failures.append("shstrtab last byte is not 0")
        if any(item["status"] != "ok" for item in info["names"]):
            failures.append("not every section name terminated inside sh_size")
        if failures:
            for failure in failures:
                print(f"FAIL: {failure}")
            raise ParseError(f"{len(failures)} name checks failed")
        print(f"PASS: all {len(info['names'])} section names decoded with NUL terminators")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("elf")
    parser.add_argument("--json-output")
    parser.add_argument("--assert-normal", action="store_true")
    args = parser.parse_args()
    try:
        info = parse_elf64(args.elf)
        print_report(info, assert_normal=args.assert_normal)
        if args.json_output:
            output = dict(info)
            output.pop("shstrtab_bytes", None)
            output["ehdr"] = dict(info["ehdr"])
            output["ehdr"].pop("e_ident", None)
            Path(args.json_output).write_text(
                json.dumps(output, ensure_ascii=False, indent=2) + "\n",
                encoding="utf-8",
            )
        if info["errors"]:
            return 2
        return 0
    except (ParseError, OSError, struct.error) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
