#!/usr/bin/env python3
"""Compare the direct Python decode with GNU readelf -hW/-SW output."""

import re
import subprocess
import sys

from elf_names import parse_elf64


def readelf(*args):
    completed = subprocess.run(
        ["readelf", *args], check=True, text=True,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    return completed.stdout


def main(path):
    info = parse_elf64(path)
    eh = info["ehdr"]
    header = readelf("-hW", path)

    patterns = {
        "e_shoff": r"Start of section headers:\s+(\d+)",
        "e_shentsize": r"Size of section headers:\s+(\d+)",
        "e_shnum": r"Number of section headers:\s+(\d+)",
        "e_shstrndx": r"Section header string table index:\s+(\d+)",
    }
    for key, pattern in patterns.items():
        match = re.search(pattern, header)
        if not match:
            print(f"FAIL: readelf -hW has no {key}")
            return 1
        readelf_value = int(match.group(1))
        python_value = eh[key]
        if key == "e_shnum" and python_value == 0 and "extended_shnum" in info:
            python_value = info["extended_shnum"]
        if key == "e_shstrndx" and python_value == 0xFFFF:
            python_value = info.get("extended_shstrndx", python_value)
        if readelf_value != python_value:
            print(f"FAIL: {key} readelf={readelf_value} python={python_value}")
            return 1
        print(f"PASS {key}: readelf={readelf_value} python={python_value}")

    sections_text = readelf("-SW", path)
    row_re = re.compile(
        r"^\s*\[\s*(\d+)\]\s*(.*?)\s+(\S+)\s+"
        r"[0-9a-fA-F]{16}\s+([0-9a-fA-F]+)\s+([0-9a-fA-F]+)"
    )
    readelf_sections = {}
    for line in sections_text.splitlines():
        match = row_re.match(line)
        if match:
            index = int(match.group(1))
            name = match.group(2)
            readelf_sections[index] = {
                "name": name,
                "sh_offset": int(match.group(4), 16),
                "sh_size": int(match.group(5), 16),
            }

    if len(readelf_sections) != len(info["sections"]):
        print(
            f"FAIL: readelf rows={len(readelf_sections)} "
            f"python sections={len(info['sections'])}"
        )
        return 1

    for item, section in zip(info["names"], info["sections"]):
        index = item["index"]
        other = readelf_sections.get(index)
        if other is None:
            print(f"FAIL: readelf missing section [{index}]")
            return 1
        if item["status"] != "ok":
            print(f"FAIL: python name for [{index}] status={item['status']}")
            return 1
        if other["name"] != item["name"]:
            print(
                f"FAIL name [{index}]: readelf={other['name']!r} "
                f"python={item['name']!r}"
            )
            return 1
        if other["sh_offset"] != section["sh_offset"]:
            print(f"FAIL sh_offset [{index}]")
            return 1
        if other["sh_size"] != section["sh_size"]:
            print(f"FAIL sh_size [{index}]")
            return 1

    print(
        f"PASS readelf -SW and Python agree on all "
        f"{len(readelf_sections)} section names, sh_offset and sh_size"
    )
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: verify_readelf.py <elf>")
    raise SystemExit(main(sys.argv[1]))
