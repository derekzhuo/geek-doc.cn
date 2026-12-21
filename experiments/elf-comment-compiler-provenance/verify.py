#!/usr/bin/env python3
"""Validate the observed .comment and DWARF relationships without third-party modules."""

import argparse
import hashlib
import re
import struct
import subprocess
from pathlib import Path


class Elf64:
    def __init__(self, path: Path):
        self.path = path
        self.data = path.read_bytes()
        if self.data[:7] != b"\x7fELF\x02\x01\x01":
            raise ValueError(f"not a little-endian ELF64: {path}")
        e_shoff = struct.unpack_from("<Q", self.data, 0x28)[0]
        e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", self.data, 0x3A)
        self.sections = {}
        raw = []
        for index in range(e_shnum):
            offset = e_shoff + index * e_shentsize
            values = struct.unpack_from("<IIQQQQIIQQ", self.data, offset)
            raw.append(values)
        shstr = raw[e_shstrndx]
        names = self.slice(shstr[4], shstr[5])
        for values in raw:
            name_offset = values[0]
            end = names.find(b"\0", name_offset)
            name = names[name_offset:end].decode("ascii", "replace")
            self.sections[name] = {
                "type": values[1],
                "flags": values[2],
                "offset": values[4],
                "size": values[5],
            }

    def slice(self, offset: int, size: int) -> bytes:
        return self.data[offset : offset + size]

    def comment_bytes(self) -> bytes:
        section = self.sections.get(".comment")
        if section is None:
            return b""
        return self.slice(section["offset"], section["size"])

    def comment_strings(self) -> list[str]:
        return [part.decode("utf-8", "replace") for part in self.comment_bytes().split(b"\0") if part]

    def build_id(self) -> str:
        output = subprocess.check_output(["readelf", "-nW", str(self.path)], text=True)
        match = re.search(r"Build ID:\s*([0-9a-f]+)", output)
        return match.group(1) if match else ""


def dwarf_lines(path: Path) -> list[str]:
    text = path.read_text(errors="replace")
    return [line.strip() for line in text.splitlines() if "DW_AT_" in line]


def producer(info: Path) -> str:
    for line in dwarf_lines(info):
        if "DW_AT_producer" in line:
            return line.split(": ", 1)[-1].strip()
    return ""


def comp_dir(info: Path) -> str:
    for line in dwarf_lines(info):
        if "DW_AT_comp_dir" in line:
            return line.split(": ")[-1].strip()
    return ""


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--build", required=True, type=Path)
    parser.add_argument("--results", required=True, type=Path)
    parser.add_argument("--require-clang", action="store_true")
    args = parser.parse_args()

    checks = 0
    failures = 0

    def check(name: str, condition: bool, detail: str = "") -> None:
        nonlocal checks, failures
        checks += 1
        if condition:
            print(f"PASS {checks:02d} {name}" + (f" :: {detail}" if detail else ""))
        else:
            failures += 1
            print(f"FAIL {checks:02d} {name}" + (f" :: {detail}" if detail else ""))

    def elf(name: str) -> Elf64:
        return Elf64(args.build / name)

    o0 = elf("gcc-O0.o")
    o2 = elf("gcc-O2.o")
    og = elf("gcc-O0-g.o")
    o2r = elf("gcc-O2-frecord.o")
    gcc_exe = elf("app-gcc")
    path_a = elf("path-a/provenance.o")
    path_b = elf("path-b/provenance.o")
    path_c = elf("path-c/provenance.o")

    check(".comment is PROGBITS and non-allocatable",
          o0.sections[".comment"]["type"] == 1 and not (o0.sections[".comment"]["flags"] & 0x2),
          f"type={o0.sections['.comment']['type']} flags=0x{o0.sections['.comment']['flags']:x}")
    check("GCC O0 and O2 produce identical .comment bytes", o0.comment_bytes() == o2.comment_bytes())
    check("-g2 does not change GCC .comment bytes", o0.comment_bytes() == og.comment_bytes())
    check("same source in path-a/path-b has identical .comment bytes",
          path_a.comment_bytes() == path_b.comment_bytes())
    check("GCC executable retains a GCC .comment string",
          any("GCC:" in s for s in gcc_exe.comment_strings()), " | ".join(gcc_exe.comment_strings()))
    check("GCC .comment contains no source filename",
          b"provenance.c" not in o0.comment_bytes())
    check("GCC .comment contains no build directory",
          b"path-a" not in path_a.comment_bytes())

    info_o0 = args.results / "readelf/gcc-O0-g.o.info.txt"
    info_o2 = args.results / "readelf/gcc-O2-frecord.o.info.txt"
    producer_o0 = producer(info_o0)
    producer_o2 = producer(info_o2)
    check("DW_AT_producer exists with -g2", bool(producer_o0), producer_o0)
    check("O0 and O2 have different DW_AT_producer text",
          bool(producer_o2) and producer_o0 != producer_o2, producer_o2)
    check("GCC producer names the same compiler release in both optimization variants",
          "13.3.0" in producer_o0 and "13.3.0" in producer_o2)
    check("object compiled without -g has no .debug_info", ".debug_info" not in o2.sections)

    command_line_path = args.results / "readelf/gcc-O2-frecord.gcc-command-line.txt"
    command_line = command_line_path.read_text(errors="replace")
    check("-frecord-gcc-switches records the optimization option",
          "-O2" in command_line)
    check("this switch record omits the explicit -D option and source filename",
          "PROVENANCE_CHANNEL=lab" not in command_line and "provenance.c" not in command_line)

    dir_a = comp_dir(args.results / "readelf/path-a.info.txt")
    dir_b = comp_dir(args.results / "readelf/path-b.info.txt")
    dir_c = comp_dir(args.results / "readelf/path-c.info.txt")
    check("DW_AT_comp_dir distinguishes path-a and path-b",
          "path-a" in dir_a and "path-b" in dir_b and dir_a != dir_b,
          f"{dir_a} <> {dir_b}")
    check("-fdebug-prefix-map rewrites DW_AT_comp_dir",
          dir_c == "/virtual/provenance-build", dir_c)

    primary_name = "app-mixed" if (args.build / "app-mixed").exists() else "app-gcc"
    primary = elf(primary_name)
    stripped = elf("app-mixed-strip")
    removed = elf("app-mixed-no-comment")
    patched = elf("app-mixed-patched")

    check("strip --strip-all preserves .comment bytes",
          stripped.comment_bytes() == primary.comment_bytes(),
          f"primary={len(primary.comment_bytes())} bytes; stripped={len(stripped.comment_bytes())}")
    check("objcopy can remove .comment", ".comment" not in removed.sections)
    check("same-length byte patch preserves file size",
          patched.path.stat().st_size == primary.path.stat().st_size)
    check("byte patch changes .comment", patched.comment_bytes() != primary.comment_bytes())
    check("patched compiler text is read back from .comment",
          any("12.3.0" in s for s in patched.comment_strings()),
          " | ".join(patched.comment_strings()))
    check("byte patch changes SHA-256",
          hashlib.sha256(patched.data).hexdigest() != hashlib.sha256(primary.data).hexdigest())
    check("removing .comment changes SHA-256",
          hashlib.sha256(removed.data).hexdigest() != hashlib.sha256(primary.data).hexdigest())
    check("same-length .comment patch leaves Build ID unchanged in this sample",
          bool(primary.build_id()) and patched.build_id() == primary.build_id(),
          primary.build_id())

    if (args.build / "app-mixed").exists() or args.require_clang:
        mixed = elf("app-mixed")
        strings = mixed.comment_strings()
        check("mixed GCC+Clang executable retains both toolchain strings",
              any("GCC:" in s for s in strings) and any("clang version" in s.lower() for s in strings),
              " | ".join(strings))
        check("mixed .comment contains at least two NUL-separated strings", len(strings) >= 2,
              f"count={len(strings)}")
        clang_info = producer(args.results / "readelf/app-mixed.info.txt")
        check("mixed executable DWARF contains a producer", bool(clang_info), clang_info)

    print(f"ASSERTIONS total={checks} failed={failures}")
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
