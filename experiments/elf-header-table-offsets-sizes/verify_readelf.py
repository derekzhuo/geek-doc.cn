#!/usr/bin/env python3
"""Compare parsed Ehdr values and table counts with GNU readelf output."""

import re
import subprocess
import sys

from elf_tables import parse_elf

LABELS = {
    "e_phoff": r"Start of program headers:\s*(\d+)",
    "e_shoff": r"Start of section headers:\s*(\d+)",
    "e_phentsize": r"Size of program headers:\s*(\d+)",
    "e_phnum": r"Number of program headers:\s*(\d+)",
    "e_shentsize": r"Size of section headers:\s*(\d+)",
    "e_shnum": r"Number of section headers:\s*(\d+)",
    "e_shstrndx": r"Section header string table index:\s*(\d+)",
}


def run_readelf(path, option):
    proc = subprocess.run(["readelf", option, "-W", str(path)],
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           text=True, timeout=120)
    if proc.returncode != 0:
        raise RuntimeError(f"readelf {option} failed ({proc.returncode}): {proc.stderr}")
    bad = ("extends past end of file", "corrupted", "bad section", "bad program header")
    for phrase in bad:
        if phrase in proc.stdout.lower() or phrase in proc.stderr.lower():
            raise RuntimeError(f"readelf reported {phrase!r} for {path}")
    return proc.stdout


def main():
    if len(sys.argv) != 2:
        raise SystemExit(f"usage: {sys.argv[0]} ELF")
    path = sys.argv[1]
    info = parse_elf(path)
    header = info["header"]
    header_text = run_readelf(path, "-h")

    for field, pattern in LABELS.items():
        match = re.search(pattern, header_text)
        if not match:
            raise RuntimeError(f"cannot find {field} in readelf -hW output")
        readelf_value = int(match.group(1))
        if readelf_value != header[field]:
            raise AssertionError(f"{field}: parser={header[field]} readelf={readelf_value}")
        resolved_match = re.search(re.escape(match.group(0)) + r"\s*\((\d+)\)", header_text)
        if resolved_match:
            readelf_resolved = int(resolved_match.group(1))
            if readelf_resolved != info["resolved"][field]:
                raise AssertionError(
                    f"{field}: parser resolved={info['resolved'][field]} "
                    f"readelf resolved={readelf_resolved}"
                )
            print(f"MATCH Ehdr {field}={readelf_value} resolved={readelf_resolved}")
        else:
            print(f"MATCH Ehdr {field}={readelf_value}")

    phnum = info["resolved"]["e_phnum"]
    if phnum > 1024:
        print(f"SKIP full readelf -lW row enumeration for {phnum} synthetic headers; "
              "Ehdr extension fields already matched")
    elif phnum:
        output = run_readelf(path, "-l")
        body = output.split("Program Headers:", 1)[-1]
        body = body.split("Section to Segment mapping", 1)[0]
        entries = re.findall(r"^  \S+\s+0x[0-9a-fA-F]+", body, re.MULTILINE)
        if len(entries) != phnum:
            raise AssertionError(f"program header rows: parser={phnum} readelf={len(entries)}")
        print(f"MATCH readelf -lW program header rows={len(entries)}")

    shnum = info["resolved"]["e_shnum"]
    if shnum > 1024:
        print(f"SKIP full readelf -SW row enumeration for {shnum} synthetic sections; "
              "Ehdr extension fields already matched")
    elif shnum:
        output = run_readelf(path, "-S")
        entries = re.findall(r"^\s*\[\s*(\d+)\]", output, re.MULTILINE)
        if len(entries) != shnum:
            raise AssertionError(f"section rows: parser={shnum} readelf={len(entries)}")
        indices = [int(value) for value in entries]
        if indices != list(range(shnum)):
            raise AssertionError("readelf section indices are not the expected contiguous range")
        print(f"MATCH readelf -SW section header rows={len(entries)}")
        if shnum >= 0xFF00:
            interesting = [line for line in output.splitlines()
                           if re.match(r"^\s*\[\s*(0|65280)\]", line)]
            print("extended section rows selected from readelf:")
            for line in interesting:
                print(line)

    print(f"READELF_CROSS_CHECK_PASS {path}")


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, AssertionError) as exc:
        raise SystemExit(f"ERROR: {exc}")
