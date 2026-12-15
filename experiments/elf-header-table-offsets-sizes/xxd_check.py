#!/usr/bin/env python3
"""Call the real xxd at the byte offsets calculated by elf_tables.py."""

import subprocess
import sys
from pathlib import Path

from elf_tables import parse_elf


def main():
    root = Path(__file__).resolve().parent
    samples = [root / "build" / name for name in ("hello-pie", "hello32.o", "true.system")]
    for path in samples:
        if not path.exists():
            print(f"SKIP {path.name}: run run.sh with KEEP_BUILD=1 first")
            continue
        info = parse_elf(path)
        header = info["header"]
        print(f"===== xxd {path.name}: Ehdr table-offset fields =====")
        start = 32 if info["class"] == "ELF64" else 28
        length = 32 if info["class"] == "ELF64" else 24
        subprocess.run(["xxd", "-g", "1", "-s", str(start), "-l", str(length), str(path)],
                       check=True)
        for label, key, offset in (
            ("program header 0", "program_table", header["e_phoff"]),
            ("section header 0", "section_table", header["e_shoff"]),
        ):
            table = info[key]
            if table["count"] == 0:
                print(f"no {label}: count=0")
                continue
            length = min(table["entry_size"], 64)
            print(f"===== xxd {path.name}: {label} at file offset {offset} =====")
            subprocess.run(["xxd", "-g", "1", "-s", str(offset), "-l", str(length), str(path)],
                           check=True)

        shstr = info["shstrtab"]
        if shstr:
            start = shstr["sh_offset"]
            length = min(shstr["sh_size"], 64)
            print(f"===== xxd {path.name}: .shstrtab at file offset {start} =====")
            subprocess.run(["xxd", "-g", "1", "-s", str(start), "-l", str(length), str(path)],
                           check=True)
            text = next((item for item in info["selected_sections"]
                         if item.get("name") == ".text"), None)
            if text:
                start = shstr["sh_offset"] + text["sh_name"]
                print(f"===== xxd {path.name}: .text name at shstrtab + sh_name "
                      f"({shstr['sh_offset']} + {text['sh_name']} = {start}) =====")
                subprocess.run(["xxd", "-g", "1", "-s", str(start), "-l", "16", str(path)],
                               check=True)


if __name__ == "__main__":
    main()
