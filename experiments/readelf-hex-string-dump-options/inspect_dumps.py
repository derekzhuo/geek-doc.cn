#!/usr/bin/env python3
"""Verify GNU readelf hex/string/relocated dumps for the supplied ELF64 files."""

import struct
import subprocess
import sys

SHT_NOBITS = 8
SHT_RELA = 4
SHT_DYNSYM = 11
SHF_ALLOC = 0x2
R_X86_64_64 = 1
R_X86_64_RELATIVE = 8

checks = 0


def check(condition, message):
    global checks
    if not condition:
        raise AssertionError(message)
    checks += 1
    print(f"PASS {checks:02d}: {message}")


def c_string(buf, offset):
    end = buf.find(b"\0", offset)
    if end < 0:
        raise ValueError(f"unterminated string at offset {offset}")
    return buf[offset:end].decode("utf-8", "replace")


class Elf64Little:
    def __init__(self, path):
        self.path = path
        with open(path, "rb") as handle:
            self.data = handle.read()
        if self.data[:7] != b"\x7fELF\x02\x01\x01":
            raise ValueError(f"{path}: expected ELF64 little-endian ELFOSABI_NONE")
        if struct.unpack_from("<H", self.data, 18)[0] != 62:
            raise ValueError(f"{path}: expected an x86-64 sample")

        self.e_shoff = struct.unpack_from("<Q", self.data, 0x28)[0]
        self.e_shentsize = struct.unpack_from("<H", self.data, 0x3A)[0]
        self.e_shnum = struct.unpack_from("<H", self.data, 0x3C)[0]
        self.e_shstrndx = struct.unpack_from("<H", self.data, 0x3E)[0]
        if not self.e_shnum or self.e_shstrndx == 0xFFFF:
            raise ValueError("extended section numbering is outside this helper")
        if self.e_shentsize != 64:
            raise ValueError(f"unexpected ELF64 section header size {self.e_shentsize}")

        self.sections = []
        for index in range(self.e_shnum):
            offset = self.e_shoff + index * self.e_shentsize
            fields = struct.unpack_from("<IIQQQQIIQQ", self.data, offset)
            section = {
                "index": index,
                "name_offset": fields[0],
                "type": fields[1],
                "flags": fields[2],
                "addr": fields[3],
                "offset": fields[4],
                "size": fields[5],
                "link": fields[6],
                "info": fields[7],
                "align": fields[8],
                "entsize": fields[9],
            }
            self.sections.append(section)

        shstr = self.sections[self.e_shstrndx]
        strings = self.file_bytes(shstr)
        for section in self.sections:
            section["name"] = c_string(strings, section["name_offset"])

    def file_bytes(self, section):
        start = section["offset"]
        end = start + section["size"]
        if end > len(self.data):
            raise ValueError(f"{section.get('name', '?')} extends past end of file")
        return self.data[start:end]

    def find(self, name):
        matches = [section for section in self.sections if section["name"] == name]
        if len(matches) != 1:
            raise ValueError(f"expected exactly one section named {name}, got {len(matches)}")
        return matches[0]

    def find_optional(self, prefix):
        matches = [section for section in self.sections if section["name"].startswith(prefix)]
        if len(matches) != 1:
            raise ValueError(f"expected one section with prefix {prefix}, got {len(matches)}")
        return matches[0]

    def in_section(self, section, address):
        return section["addr"] <= address < section["addr"] + section["size"]


def readelf(*args):
    result = subprocess.run(
        ["readelf", *args],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        env={"LC_ALL": "C", "PATH": "/usr/local/bin:/usr/bin:/bin"},
    )
    return (
        result.returncode,
        result.stdout.decode("latin-1"),
        result.stderr.decode("latin-1"),
    )


def hex_records(output):
    """Return (displayed_address, bytes) pairs from GNU readelf -x/-R output."""
    records = []
    for line in output.splitlines():
        match = re_hex_line(line)
        if not match:
            continue
        address = int(match.group(1), 16)
        rest = match.group(2)
        # Four 32-bit words occupy 35 columns; the remainder is the ASCII column.
        hex_field = rest[:35]
        tokens = hex_field.split()
        raw = bytearray()
        for token in tokens:
            if len(token) not in (2, 4, 6, 8):
                raise ValueError(f"unexpected hex token {token!r}")
            raw.extend(bytes.fromhex(token))
        records.append((address, bytes(raw)))
    return records


def re_hex_line(line):
    import re

    return re.match(r"^\s*0x([0-9a-fA-F]+)\s+(.*)$", line)


def dump_bytes(output):
    return b"".join(raw for _, raw in hex_records(output))


def check_hex_coordinates(elf, section, output, label):
    records = hex_records(output)
    check(bool(records), f"{label}: at least one hex row was printed")
    check(
        records[0][0] == section["addr"],
        f"{label}: first address 0x{records[0][0]:x} equals sh_addr 0x{section['addr']:x}",
    )
    expected_address = section["addr"]
    address_ok = True
    for address, raw in records:
        if address != expected_address:
            address_ok = False
        expected_address += len(raw)
    check(address_ok, f"{label}: address column advances by each row's byte count")
    actual = dump_bytes(output)
    check(
        actual == elf.file_bytes(section),
        f"{label}: dumped bytes match file range sh_offset=0x{section['offset']:x}, "
        f"sh_size=0x{section['size']:x}",
    )
    check(
        len(actual) == section["size"],
        f"{label}: dump covers all 0x{section['size']:x} section bytes",
    )


def parse_strings(output):
    import re

    entries = []
    pattern = re.compile(r"^\s*\[\s*([0-9a-fA-F]+)\]\s+(.*)$")
    for line in output.splitlines():
        match = pattern.match(line)
        if match:
            entries.append((int(match.group(1), 16), match.group(2)))
    return entries


def parse_rela(elf, section):
    if section["type"] != SHT_RELA or section["entsize"] != 24:
        raise ValueError(f"{section['name']}: not an ELF64 RELA table")
    raw = elf.file_bytes(section)
    for offset in range(0, len(raw), 24):
        r_offset, r_info, r_addend = struct.unpack_from("<QQq", raw, offset)
        yield r_offset, r_info, r_addend


def symbol_at(elf, symtab, index):
    raw = elf.file_bytes(symtab)
    offset = index * symtab["entsize"]
    st_name, st_info, st_other, st_shndx, st_value, st_size = struct.unpack_from(
        "<IBBHQQ", raw, offset
    )
    return {"name_offset": st_name, "value": st_value, "shndx": st_shndx}


def main():
    pie_path = sys.argv[1] if len(sys.argv) > 1 else "dump-sample-pie"
    obj_path = sys.argv[2] if len(sys.argv) > 2 else "dump-sample.o"
    pie = Elf64Little(pie_path)
    obj = Elf64Little(obj_path)
    _, version_out, _ = readelf("--version")
    readelf_version = version_out.splitlines()[0] if version_out else "unknown readelf"

    print("PIE selected sections:")
    for section in pie.sections:
        if section["name"] in {
            ".note.gnu.build-id",
            ".dynstr",
            ".rodata",
            ".data.rel.ro",
            ".data",
            ".bss",
            ".comment",
        }:
            print(
                f"  [{section['index']:2d}] {section['name']:20s} "
                f"type={section['type']} addr=0x{section['addr']:x} "
                f"off=0x{section['offset']:x} size=0x{section['size']:x}"
            )

    print("\n-- -x raw bytes and coordinates --")
    for name in (".comment", ".rodata", ".dynstr", ".note.gnu.build-id", ".data"):
        section = pie.find(name)
        rc, out, err = readelf("-x", name, pie.path)
        check(rc == 0, f"readelf -x {name}: exit code 0")
        check_hex_coordinates(pie, section, out, name)

    comment = pie.find(".comment")
    rc, long_out, _ = readelf(f"--hex-dump=.comment", pie.path)
    _, short_out, _ = readelf("-x", ".comment", pie.path)
    check(rc == 0 and long_out == short_out, "--hex-dump=.comment matches -x .comment")
    rc, index_out, _ = readelf("-x", str(comment["index"]), pie.path)
    check(
        rc == 0 and dump_bytes(index_out) == dump_bytes(short_out),
        f"-x {comment['index']} selects the same section as -x .comment",
    )

    print("\n-- -p strings and offsets --")
    dynstr = pie.find(".dynstr")
    dynsym = pie.find(".dynsym")
    check(dynsym["type"] == SHT_DYNSYM, ".dynsym has SHT_DYNSYM type")
    check(
        dynsym["link"] == dynstr["index"],
        f".dynsym sh_link={dynsym['link']} points to .dynstr[{dynstr['index']}]",
    )
    dynstr_raw = pie.file_bytes(dynstr)
    printf_name_offset = None
    for index in range(dynsym["size"] // dynsym["entsize"]):
        symbol = symbol_at(pie, dynsym, index)
        if c_string(dynstr_raw, symbol["name_offset"]) == "printf":
            printf_name_offset = symbol["name_offset"]
            break
    check(printf_name_offset is not None, "printf found in .dynsym")

    rc, dynstr_p, _ = readelf("-p", ".dynstr", pie.path)
    check(rc == 0 and bool(parse_strings(dynstr_p)), "-p .dynstr prints string entries")
    entries = parse_strings(dynstr_p)
    matching = [text for offset, text in entries if offset == printf_name_offset]
    check(
        any(text.startswith("printf") for text in matching),
        f"-p .dynstr [0x{printf_name_offset:x}] matches printf st_name",
    )
    rc, index_p, _ = readelf("-p", str(dynstr["index"]), pie.path)
    check(
        rc == 0 and parse_strings(index_p) == entries,
        f"-p {dynstr['index']} and -p .dynstr produce the same entries",
    )
    rc, long_p, _ = readelf("--string-dump=.dynstr", pie.path)
    check(rc == 0 and long_p == dynstr_p, "--string-dump=.dynstr matches -p .dynstr")

    rodata = pie.find(".rodata")
    rodata_raw = pie.file_bytes(rodata)
    ro_offset = rodata_raw.find(b"ELF-DUMP-RODATA-014")
    check(ro_offset >= 0, "rodata contains the known ASCII marker")
    _, rodata_p, _ = readelf("-p", ".rodata", pie.path)
    ro_entries = parse_strings(rodata_p)
    check(
        any(offset == ro_offset and text.startswith("ELF-DUMP-RODATA-014")
            for offset, text in ro_entries),
        f"-p .rodata offset 0x{ro_offset:x} is section-relative, not sh_addr "
        f"0x{rodata['addr']:x} or sh_offset 0x{rodata['offset']:x}",
    )

    comment_raw = pie.file_bytes(comment)
    gcc_offset = comment_raw.find(b"GCC:")
    _, comment_p, _ = readelf("-p", ".comment", pie.path)
    comment_entries = parse_strings(comment_p)
    check(
        any(offset == gcc_offset and text.startswith("GCC:")
            for offset, text in comment_entries),
        f"-p .comment reports GCC at raw section offset 0x{gcc_offset:x}",
    )

    note = pie.find(".note.gnu.build-id")
    _, note_p, _ = readelf("-p", note["name"], pie.path)
    _, notes, _ = readelf("-nW", pie.path)
    check(
        any(text == "GNU" for _, text in parse_strings(note_p))
        and "Build ID:" in notes,
        "-p .note.gnu.build-id only scans text; -nW parses the NOTE and prints Build ID",
    )

    print("\n-- -R on the linked PIE --")
    rela_dyn = pie.find(".rela.dyn")
    relative_offsets = []
    for r_offset, r_info, _ in parse_rela(pie, rela_dyn):
        if (r_info & 0xFFFFFFFF) == R_X86_64_RELATIVE:
            relative_offsets.append(r_offset)
    for name in (".data", ".data.rel.ro"):
        section = pie.find(name)
        hits = [value for value in relative_offsets if pie.in_section(section, value)]
        check(bool(hits), f"{name}: .rela.dyn has R_X86_64_RELATIVE entries at "
                          + ", ".join(f"0x{x:x}" for x in hits))
        _, x_out, _ = readelf("-x", name, pie.path)
        rc, r_out, err = readelf("-R", name, pie.path)
        check(rc == 0, f"readelf -R {name}: exit code 0")
        changed = dump_bytes(x_out) != dump_bytes(r_out)
        print(f"  OBSERVATION: -R {name} changed_bytes={changed}; stderr={err.strip()!r}")
        if "2.42" in readelf_version:
            check(not changed, f"GNU readelf 2.42 leaves {name} bytes unchanged in this PIE")
        else:
            print(f"  NOTE: the unchanged-PIE expectation is pinned to 2.42; "
                  f"recorded changed_bytes={changed} for {readelf_version}")

    print("\n-- -R on the relocatable object --")
    target = obj.find_optional(".data.rel.ro")
    target_index = target["index"]
    rela_candidates = [
        section for section in obj.sections
        if section["type"] == SHT_RELA and section["info"] == target_index
    ]
    check(len(rela_candidates) == 1,
          f"{target['name']}: one associated RELA section via sh_info")
    rela = rela_candidates[0]
    symtab = obj.sections[rela["link"]]
    _, x_out, x_err = readelf("-x", target["name"], obj.path)
    rc, r_out, r_err = readelf("-R", target["name"], obj.path)
    check(rc == 0, f"readelf -R {target['name']}: exit code 0")
    x_bytes = dump_bytes(x_out)
    r_bytes = dump_bytes(r_out)
    check("NOT been applied" in x_err + x_out,
          "-x warns that relocations against this section were not applied")
    check(x_bytes != r_bytes, "-R changes the pointer bytes in the object")
    for r_offset, r_info, r_addend in parse_rela(obj, rela):
        symbol_index = r_info >> 32
        relocation_type = r_info & 0xFFFFFFFF
        check(relocation_type == R_X86_64_64,
              f"{rela['name']}: r_offset=0x{r_offset:x} uses R_X86_64_64")
        symbol = symbol_at(obj, symtab, symbol_index)
        expected = symbol["value"] + r_addend
        actual = struct.unpack_from("<Q", r_bytes, r_offset)[0]
        raw_value = struct.unpack_from("<Q", x_bytes, r_offset)[0]
        check(actual == expected,
              f"-R writes S+A=0x{expected:x} at section offset 0x{r_offset:x}")
        check(raw_value != expected,
              f"-x keeps the pre-link value 0x{raw_value:x} at the same position")

    rc, long_r, _ = readelf(f"--relocated-dump={target['name']}", obj.path)
    check(rc == 0 and long_r == r_out,
          "--relocated-dump matches -R for the object pointer section")

    text = obj.find(".text")
    _, text_x, _ = readelf("-x", ".text", obj.path)
    rc, text_r, text_r_err = readelf("-R", ".text", obj.path)
    check(rc == 0, "readelf -R .text: exit code 0 despite an unsupported relocation")
    check(dump_bytes(text_x) != dump_bytes(text_r),
          "-R applies supported PC-relative relocations in .text")
    check("unsupported reloc type 4" in text_r_err + text_r,
          "-R reports that R_X86_64_PLT32 (type 4) could not be applied")

    print("\n-- selector and empty-section edge cases --")
    rc, missing_out, missing_err = readelf("-x", ".no-such-section", pie.path)
    check("not dumped" in missing_err + missing_out and rc in (0, 1),
          f"missing section name: warning recorded, rc={rc}")
    rc, bad_out, bad_err = readelf("-x", "999", pie.path)
    check("not dumped" in bad_err + bad_out and rc in (0, 1),
          f"out-of-range numeric index: warning recorded, rc={rc}")
    rc, bss_out, bss_err = readelf("-x", ".bss", pie.path)
    check(rc == 0 and "no data to dump" in bss_out + bss_err,
          "-x .bss: NOBITS section reports that it has no data")
    rc, all_out, all_err = readelf("-x", "all", pie.path)
    check("not dumped" in all_out + all_err,
          "-x all is treated as a literal section name, not a dump-everything switch")
    rc, multi_out, _ = readelf("-x", ".comment", "-p", ".comment", pie.path)
    check(rc == 0 and "Hex dump of section '.comment'" in multi_out
          and "String dump of section '.comment'" in multi_out,
          "repeated -x and -p options dump multiple selected sections in one invocation")

    print(f"\nALL_ASSERTIONS_PASSED={checks}")


if __name__ == "__main__":
    main()
