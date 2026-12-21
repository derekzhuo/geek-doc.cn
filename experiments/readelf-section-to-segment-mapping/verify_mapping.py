#!/usr/bin/env python3
"""Independently parse ELF64 headers and verify readelf's section mapping."""

import argparse
import struct
import subprocess
import sys

SHT_NOBITS = 8
SHF_ALLOC = 0x2
SHF_WRITE = 0x1
SHF_EXECINSTR = 0x4
PF_X = 0x1
PF_W = 0x2
PF_R = 0x4
PT_LOAD = 1
PT_DYNAMIC = 2
PT_NOTE = 4
PT_PHDR = 6
PT_GNU_STACK = 0x6474E551
PT_GNU_RELRO = 0x6474E552


class Elf64File:
    def __init__(self, path):
        self.path = path
        with open(path, "rb") as handle:
            self.data = handle.read()

        if self.data[:7] != b"\x7fELF\x02\x01\x01":
            raise ValueError("this verifier expects a little-endian ELF64 file")

        header = struct.unpack_from("<HHIQQQIHHHHHH", self.data, 16)
        (self.e_type, self.e_machine, _version, _entry, self.e_phoff,
         self.e_shoff, _flags, _ehsize, self.e_phentsize, self.e_phnum,
         self.e_shentsize, self.e_shnum, self.e_shstrndx) = header

        if self.e_phnum == 0xFFFF or self.e_shnum == 0 or self.e_shnum >= 0xFF00:
            raise ValueError("extended section/program-header numbering is outside this sample")

        self.sections = []
        for index in range(self.e_shnum):
            offset = self.e_shoff + index * self.e_shentsize
            values = struct.unpack_from("<IIQQQQIIQQ", self.data, offset)
            section = dict(zip(
                ["name_offset", "type", "flags", "addr", "file_offset",
                 "size", "link", "info", "align", "entsize"], values))
            section["index"] = index
            section["name"] = ""
            self.sections.append(section)

        strings = self.sections[self.e_shstrndx]
        string_table = self.data[strings["file_offset"]:
                                 strings["file_offset"] + strings["size"]]
        for section in self.sections:
            start = section["name_offset"]
            end = string_table.find(b"\0", start)
            if end < 0:
                raise ValueError("unterminated section name")
            section["name"] = string_table[start:end].decode("ascii")

        self.program_headers = []
        for index in range(self.e_phnum):
            offset = self.e_phoff + index * self.e_phentsize
            values = struct.unpack_from("<IIQQQQQQ", self.data, offset)
            phdr = dict(zip(
                ["type", "flags", "file_offset", "vaddr", "paddr",
                 "filesz", "memsz", "align"], values))
            phdr["index"] = index
            self.program_headers.append(phdr)

    def section(self, name):
        matches = [item for item in self.sections if item["name"] == name]
        if len(matches) != 1:
            raise AssertionError("expected exactly one section %s, got %d" %
                                 (name, len(matches)))
        return matches[0]

    def segments_for_section(self, name, predicate=None):
        section = self.section(name)
        result = []
        for phdr in self.program_headers:
            if predicate is not None and not predicate(phdr):
                continue
            start = phdr["vaddr"]
            end = start + phdr["memsz"]
            if (section["flags"] & SHF_ALLOC and
                    start <= section["addr"] and
                    section["addr"] + section["size"] <= end):
                result.append(phdr["index"])
        return result


def parse_readelf_mapping(output, phnum):
    lines = output.splitlines()
    try:
        marker = lines.index(" Section to Segment mapping:")
    except ValueError:
        for index, line in enumerate(lines):
            if line.strip() == "Section to Segment mapping:":
                marker = index
                break
        else:
            raise AssertionError("Section to Segment mapping not found")

    mapping = {}
    for line in lines[marker + 1:]:
        stripped = line.strip()
        if not stripped or stripped == "Segment Sections...":
            continue
        fields = stripped.split()
        if not fields[0].isdigit():
            continue
        index = int(fields[0])
        if index in mapping:
            raise AssertionError("duplicate mapping row %d" % index)
        mapping[index] = fields[1:]

    if set(mapping) != set(range(phnum)):
        raise AssertionError("mapping rows do not cover every program header")
    return mapping


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("elf")
    parser.add_argument("--readelf", default="readelf")
    args = parser.parse_args()

    elf = Elf64File(args.elf)
    proc = subprocess.run([args.readelf, "-lW", args.elf],
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                          text=True, check=True)
    actual = parse_readelf_mapping(proc.stdout, len(elf.program_headers))
    checks = 0

    def check(condition, message):
        nonlocal checks
        checks += 1
        if not condition:
            raise AssertionError(message)

    check(elf.e_machine == 62, "sample must be ELF64 x86-64")
    check(len(elf.sections) > 20, "section table is unexpectedly small")
    check(len(elf.program_headers) >= 10, "program-header table is unexpectedly small")

    names = {section["name"] for section in elf.sections}
    required = {".text", ".rodata", ".data", ".bss", ".dynsym", ".dynstr",
                ".symtab", ".strtab", ".shstrtab", ".debug_info",
                ".debug_line", ".note.gnu.build-id", ".note.ABI-tag",
                ".dynamic", ".got"}
    check(required <= names, "missing required sections: %s" %
          ", ".join(sorted(required - names)))

    known_names = names - {""}
    for index, listed in actual.items():
        check(set(listed) <= known_names,
              "row %d lists unknown section names: %s" % (index, listed))

    expected = {}
    partial = {}
    for phdr in elf.program_headers:
        start = phdr["vaddr"]
        end = start + phdr["memsz"]
        expected[phdr["index"]] = []
        partial[phdr["index"]] = []
        for section in elf.sections[1:]:
            if not (section["flags"] & SHF_ALLOC) or section["size"] == 0:
                continue
            sec_start = section["addr"]
            sec_end = sec_start + section["size"]
            contained = start <= sec_start and sec_end <= end
            intersects = sec_start < end and sec_end > start
            if contained:
                expected[phdr["index"]].append(section["name"])
            elif intersects:
                partial[phdr["index"]].append(section["name"])

        check(actual[phdr["index"]] == expected[phdr["index"]],
              "mapping mismatch at row %d:\nactual=%s\nexpected=%s" %
              (phdr["index"], actual[phdr["index"]], expected[phdr["index"]]))

    text_loads = [elf.program_headers[i] for i in
                  elf.segments_for_section(".text", lambda p: p["type"] == PT_LOAD)]
    rodata_loads = [elf.program_headers[i] for i in
                    elf.segments_for_section(".rodata", lambda p: p["type"] == PT_LOAD)]
    data_loads = [elf.program_headers[i] for i in
                  elf.segments_for_section(".data", lambda p: p["type"] == PT_LOAD)]
    bss_loads = [elf.program_headers[i] for i in
                 elf.segments_for_section(".bss", lambda p: p["type"] == PT_LOAD)]

    check(len(text_loads) == 1 and text_loads[0]["flags"] & PF_X,
          ".text must belong to exactly one executable PT_LOAD")
    check(len(rodata_loads) == 1 and not rodata_loads[0]["flags"] & PF_X,
          ".rodata must belong to exactly one non-executable PT_LOAD")
    check(len(data_loads) == 1 and data_loads[0]["flags"] & PF_W,
          ".data must belong to exactly one writable PT_LOAD")
    check([p["index"] for p in bss_loads] == [p["index"] for p in data_loads],
          ".bss must share the data LOAD in this sample")
    check(elf.section(".bss")["type"] == SHT_NOBITS, ".bss must be SHT_NOBITS")
    check(data_loads[0]["memsz"] > data_loads[0]["filesz"],
          "the data LOAD must have a BSS memory/file size difference")

    for name in (".dynsym", ".dynstr"):
        indexes = elf.segments_for_section(name, lambda p: p["type"] == PT_LOAD)
        check(len(indexes) == 1, "%s must have one LOAD owner" % name)

    note_segments = [p for p in elf.program_headers if p["type"] == PT_NOTE]
    check(note_segments, "PT_NOTE is missing")
    for name in (".note.gnu.build-id", ".note.ABI-tag"):
        note_indexes = elf.segments_for_section(name, lambda p: p["type"] == PT_NOTE)
        check(note_indexes, "%s must be listed by a PT_NOTE segment" % name)
        check(len(elf.segments_for_section(name, lambda p: p["type"] == PT_LOAD)) == 1,
              "%s must also belong to one LOAD" % name)

    stack = [p for p in elf.program_headers if p["type"] == PT_GNU_STACK]
    check(len(stack) == 1, "expected one PT_GNU_STACK")
    check(not stack[0]["flags"] & PF_X, "GNU_STACK should be non-executable")
    check(actual[stack[0]["index"]] == [], "GNU_STACK must not list sections")

    relro = [p for p in elf.program_headers if p["type"] == PT_GNU_RELRO]
    check(len(relro) == 1, "expected one PT_GNU_RELRO")
    relro_index = relro[0]["index"]
    check(".dynamic" in actual[relro_index], "GNU_RELRO should cover .dynamic")
    check(".got" in actual[relro_index], "GNU_RELRO should cover .got")

    dynamic = [p for p in elf.program_headers if p["type"] == PT_DYNAMIC]
    check(len(dynamic) == 1 and actual[dynamic[0]["index"]] == [".dynamic"],
          "PT_DYNAMIC should list exactly .dynamic")

    unmapped_required = [".symtab", ".strtab", ".shstrtab", ".debug_info",
                          ".debug_line", ".debug_aranges", ".debug_abbrev",
                          ".debug_str", ".debug_line_str", ".comment"]
    for name in unmapped_required:
        if name not in names:
            continue
        owners = [index for index, sections in actual.items() if name in sections]
        check(not owners, "%s unexpectedly appears in mapping rows %s" % (name, owners))
        check(not elf.section(name)["flags"] & SHF_ALLOC,
              "%s should not have SHF_ALLOC in this sample" % name)

    print("== independent ELF64 parsing ==")
    print("sections=%d program_headers=%d" %
          (len(elf.sections), len(elf.program_headers)))
    for phdr in elf.program_headers:
        print("ROW[%02d] type=%-12s flags=%d vaddr=0x%x filesz=0x%x memsz=0x%x" %
              (phdr["index"], phdr["type"], phdr["flags"], phdr["vaddr"],
               phdr["filesz"], phdr["memsz"]))
        print("  sections: %s" % " ".join(actual[phdr["index"]]))
        if partial[phdr["index"]]:
            print("  intersecting but not contained/listed: %s" %
                  " ".join(partial[phdr["index"]]))

    print("== key ownership ==")
    for name in (".text", ".rodata", ".data", ".bss", ".dynsym", ".dynstr",
                 ".note.gnu.build-id", ".note.ABI-tag", ".dynamic",
                 ".symtab", ".strtab", ".shstrtab", ".debug_info",
                 ".debug_line"):
        owners = [index for index, sections in actual.items() if name in sections]
        print("%-20s rows=%s" % (name, owners if owners else "UNMAPPED"))

    print("PASS: %d assertions; all mapping rows match address-range derivation" % checks)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (AssertionError, ValueError, struct.error) as exc:
        print("FAIL: %s" % exc, file=sys.stderr)
        sys.exit(1)
