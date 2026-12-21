#!/usr/bin/env python3
"""Read the ELF header flags and GNU ABI-tag without executing the sample."""

import argparse
import json
import struct
from pathlib import Path

OSABI_NAMES = {
    0: "NONE/SYSV",
    1: "HPUX",
    2: "NETBSD",
    3: "GNU/LINUX",
    6: "SOLARIS",
    7: "AIX",
    8: "IRIX",
    9: "FREEBSD",
    10: "TRU64",
    11: "MODESTO",
    12: "OPENBSD",
    64: "ARM_AEABI",
    97: "ARM",
    255: "STANDALONE",
}

NOTE_OS_NAMES = {0: "Linux", 1: "GNU", 2: "Solaris", 3: "FreeBSD"}


def align4(value):
    return (value + 3) & ~3


def section_headers(data, endian, is64):
    if is64:
        shoff = struct.unpack_from(endian + "Q", data, 40)[0]
        shentsize, shnum, shstrndx = struct.unpack_from(endian + "HHH", data, 58)
        fmt = endian + "IIQQQQIIQQ"
    else:
        shoff = struct.unpack_from(endian + "I", data, 32)[0]
        shentsize, shnum, shstrndx = struct.unpack_from(endian + "HHH", data, 46)
        fmt = endian + "IIIIIIIIII"

    if shoff == 0 or shnum == 0 or shstrndx >= shnum:
        return [], 0

    sections = []
    for index in range(shnum):
        offset = shoff + index * shentsize
        fields = struct.unpack_from(fmt, data, offset)
        sections.append(
            {
                "name_offset": fields[0],
                "type": fields[1],
                "offset": fields[4],
                "size": fields[5],
                "link": fields[6],
            }
        )
    return sections, shstrndx


def section_name(data, string_table, name_offset):
    start = string_table["offset"] + name_offset
    end = data.find(b"\0", start)
    if end < 0:
        return ""
    return data[start:end].decode("utf-8", errors="replace")


def parse_abi_tag(data, endian, sections, names):
    for section, name in zip(sections, names):
        if name != ".note.ABI-tag":
            continue
        start = section["offset"]
        end = start + section["size"]
        cursor = start
        while cursor + 12 <= end:
            namesz, descsz, note_type = struct.unpack_from(endian + "III", data, cursor)
            name_start = cursor + 12
            desc_start = name_start + align4(namesz)
            desc_end = desc_start + descsz
            owner = data[name_start : name_start + namesz].rstrip(b"\0")
            if (
                note_type == 1
                and owner == b"GNU"
                and descsz >= 16
                and desc_end <= len(data)
            ):
                os_id, major, minor, patch = struct.unpack_from(
                    endian + "IIII", data, desc_start
                )
                return {
                    "owner": "GNU",
                    "type": "NT_GNU_ABI_TAG",
                    "os_id": os_id,
                    "os": NOTE_OS_NAMES.get(os_id, str(os_id)),
                    "version": [major, minor, patch],
                }
            cursor = desc_start + align4(descsz)
    return None


def inspect(path):
    data = Path(path).read_bytes()
    if data[:4] != b"\x7fELF":
        raise ValueError(f"{path}: not an ELF file")

    ei_class = data[4]
    ei_data = data[5]
    if ei_class not in (1, 2) or ei_data not in (1, 2):
        raise ValueError(f"{path}: unsupported ELF class/data encoding")

    is64 = ei_class == 2
    endian = "<" if ei_data == 1 else ">"
    machine = struct.unpack_from(endian + "H", data, 18)[0]
    flags_offset = 48 if is64 else 36
    e_flags = struct.unpack_from(endian + "I", data, flags_offset)[0]

    sections, shstrndx = section_headers(data, endian, is64)
    names = []
    if sections:
        string_table = sections[shstrndx]
        names = [section_name(data, string_table, s["name_offset"]) for s in sections]

    abi_tag = parse_abi_tag(data, endian, sections, names) if sections else None
    return {
        "path": str(path),
        "class": "ELF64" if is64 else "ELF32",
        "data": "LSB" if ei_data == 1 else "MSB",
        "machine": machine,
        "osabi": data[7],
        "osabi_name": OSABI_NAMES.get(data[7], "UNKNOWN"),
        "abiversion": data[8],
        "e_flags": e_flags,
        "e_flags_offset": flags_offset,
        "abi_tag": abi_tag,
        "has_abi_tag_section": ".note.ABI-tag" in names,
        "has_build_id_section": ".note.gnu.build-id" in names,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("files", nargs="+")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()

    results = [inspect(path) for path in args.files]
    if args.json:
        print(json.dumps(results, ensure_ascii=False, indent=2))
        return

    for item in results:
        tag = "-"
        if item["abi_tag"]:
            abi = item["abi_tag"]
            version = ".".join(str(part) for part in abi["version"])
            tag = f"{abi['os']} {version}"
        print(
            f"{Path(item['path']).name}: "
            f"{item['class']} {item['data']} "
            f"osabi={item['osabi']} "
            f"abiver={item['abiversion']} "
            f"flags=0x{item['e_flags']:x}@off{item['e_flags_offset']} "
            f"tag={tag} "
            f"tagsec={int(item['has_abi_tag_section'])} "
            f"buildid={int(item['has_build_id_section'])}"
        )


if __name__ == "__main__":
    main()
