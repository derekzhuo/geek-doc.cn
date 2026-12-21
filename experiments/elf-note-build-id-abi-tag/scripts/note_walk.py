#!/usr/bin/env python3
"""Parse ELF64 little-endian SHT_NOTE and PT_NOTE records without dependencies."""

import argparse
import struct
import sys

SHT_NOTE = 7
PT_NOTE = 4
NT_GNU_ABI_TAG = 1
NT_GNU_BUILD_ID = 3


def align4(value):
    return (value + 3) & ~3


class ElfFile:
    def __init__(self, path):
        self.path = path
        with open(path, "rb") as stream:
            self.data = stream.read()
        if len(self.data) < 64 or self.data[:4] != b"\x7fELF":
            raise ValueError(f"{path}: not an ELF file")
        if self.data[4] != 2 or self.data[5] != 1:
            raise ValueError(f"{path}: only ELF64 little-endian is supported")
        self.header = struct.unpack_from("<16sHHIQQQIHHHHHH", self.data, 0)
        (_, _, _, _, _, self.phoff, self.shoff, _, _, self.phentsize,
         self.phnum, self.shentsize, self.shnum, self.shstrndx) = self.header
        self.sections = self._read_sections()
        self.segment_headers = self._read_segments()

    def _unpack(self, fmt, offset):
        size = struct.calcsize(fmt)
        if offset < 0 or offset + size > len(self.data):
            raise ValueError(f"{self.path}: structure at {offset:#x} is outside the file")
        return struct.unpack_from(fmt, self.data, offset)

    def _read_sections(self):
        sections = []
        if self.shoff == 0 or self.shnum == 0:
            return sections
        for index in range(self.shnum):
            offset = self.shoff + index * self.shentsize
            values = self._unpack("<IIQQQQIIQQ", offset)
            sections.append({
                "index": index,
                "name_offset": values[0],
                "type": values[1],
                "flags": values[2],
                "addr": values[3],
                "offset": values[4],
                "size": values[5],
                "link": values[6],
                "info": values[7],
                "align": values[8],
                "entsize": values[9],
            })
        if self.shstrndx < len(sections):
            strings = sections[self.shstrndx]
            pool = self._section_bytes(strings)
            for section in sections:
                start = section["name_offset"]
                end = pool.find(b"\0", start)
                if start < len(pool) and end >= 0:
                    section["name"] = pool[start:end].decode("utf-8", "replace")
                else:
                    section["name"] = f"<bad-name-{start}>"
        else:
            for section in sections:
                section["name"] = f"<section-{section['index']}>"
        return sections

    def _read_segments(self):
        segments = []
        if self.phoff == 0 or self.phnum == 0:
            return segments
        for index in range(self.phnum):
            offset = self.phoff + index * self.phentsize
            values = self._unpack("<IIQQQQQQ", offset)
            segments.append({
                "index": index,
                "type": values[0],
                "flags": values[1],
                "offset": values[2],
                "vaddr": values[3],
                "filesz": values[5],
                "memsz": values[6],
                "align": values[7],
            })
        return segments

    def _section_bytes(self, section):
        start = section["offset"]
        end = start + section["size"]
        if start > len(self.data) or end > len(self.data):
            raise ValueError(f"{self.path}: section {section['name']} extends past EOF")
        return self.data[start:end]

    def notes(self, offset, size):
        end = offset + size
        if offset > len(self.data) or end > len(self.data):
            raise ValueError(f"{self.path}: note range {offset:#x}+{size:#x} is outside the file")
        cursor = offset
        index = 0
        while cursor < end:
            if cursor + 12 > end:
                raise ValueError(f"{self.path}: truncated note header at {cursor:#x}")
            namesz, descsz, note_type = struct.unpack_from("<III", self.data, cursor)
            name_start = cursor + 12
            desc_start = name_start + align4(namesz)
            next_offset = desc_start + align4(descsz)
            if name_start + namesz > end or desc_start + descsz > end or next_offset > end:
                raise ValueError(f"{self.path}: truncated note at {cursor:#x}")
            name = self.data[name_start:name_start + namesz]
            desc = self.data[desc_start:desc_start + descsz]
            yield {
                "index": index,
                "offset": cursor,
                "namesz": namesz,
                "descsz": descsz,
                "type": note_type,
                "name": name,
                "desc": desc,
                "name_padding": self.data[name_start + namesz:desc_start],
                "desc_padding": self.data[desc_start + descsz:next_offset],
                "next": next_offset,
            }
            index += 1
            cursor = next_offset

    def decode_description(self, note):
        owner = note["name"].rstrip(b"\0")
        if owner != b"GNU":
            return None
        if note["type"] == NT_GNU_BUILD_ID:
            return "build_id=" + note["desc"].hex()
        if note["type"] == NT_GNU_ABI_TAG and len(note["desc"]) == 16:
            os_id, major, minor, patch = struct.unpack("<IIII", note["desc"])
            os_name = {0: "Linux", 1: "GNU", 2: "Solaris", 3: "FreeBSD"}.get(
                os_id, f"OS-{os_id}")
            return f"ABI-tag os={os_name}({os_id}) version={major}.{minor}.{patch}"
        return None


def print_note(path, container, note, show_bytes):
    name_repr = repr(note["name"])
    print(
        f"  {container}[{note['index']}] fileoff=0x{note['offset']:x} "
        f"namesz={note['namesz']} descsz={note['descsz']} type={note['type']} "
        f"name={name_repr} next=0x{note['next']:x}"
    )
    decoded = path.decode_description(note)
    if decoded:
        print(f"    {decoded}")
    if show_bytes:
        print(f"    desc_hex={note['desc'].hex()}")
        print(
            f"    name_padding={note['name_padding'].hex() or '-'} "
            f"desc_padding={note['desc_padding'].hex() or '-'}"
        )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("files", nargs="+")
    parser.add_argument("--build-id-only", action="store_true")
    parser.add_argument("--segments", action="store_true", help="also parse PT_NOTE segments")
    args = parser.parse_args()

    for filename in args.files:
        elf = ElfFile(filename)
        if args.build_id_only:
            values = []
            for section in elf.sections:
                if section["type"] != SHT_NOTE or section["name"] != ".note.gnu.build-id":
                    continue
                for note in elf.notes(section["offset"], section["size"]):
                    if note["name"].rstrip(b"\0") == b"GNU" and note["type"] == NT_GNU_BUILD_ID:
                        values.append(note["desc"].hex())
            if len(values) > 1:
                raise ValueError(f"{filename}: multiple GNU build-id notes")
            print(values[0] if values else "-")
            continue

        print(f"FILE {filename}")
        for section in elf.sections:
            if section["type"] != SHT_NOTE:
                continue
            print(
                f"  SECTION {section['name']} index={section['index']} "
                f"offset=0x{section['offset']:x} size={section['size']} "
                f"align={section['align']}"
            )
            for note in elf.notes(section["offset"], section["size"]):
                print_note(elf, section["name"], note, True)

        if args.segments:
            for segment in elf.segment_headers:
                if segment["type"] != PT_NOTE:
                    continue
                print(
                    f"  PT_NOTE[{segment['index']}] offset=0x{segment['offset']:x} "
                    f"filesz={segment['filesz']} align={segment['align']}"
                )
                for note in elf.notes(segment["offset"], segment["filesz"]):
                    print_note(elf, f"PT_NOTE[{segment['index']}]", note, False)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, struct.error) as exc:
        print(f"error: {exc}", file=sys.stderr)
        sys.exit(1)
