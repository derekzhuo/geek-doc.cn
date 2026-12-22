#!/usr/bin/env python3
"""Map FRAME_PC/FRAME_LR values from a QEMU log to source and disassembly."""

import argparse
import re
import subprocess
import sys


def run(cmd: list[str]) -> str:
    print("+ " + " ".join(cmd))
    result = subprocess.run(cmd, text=True, capture_output=True, check=False)
    if result.stdout:
        print(result.stdout, end="")
    if result.stderr:
        print(result.stderr, end="", file=sys.stderr)
    return result.stdout


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--elf", required=True)
    parser.add_argument("--log", required=True)
    parser.add_argument("--addr2line", default="arm-none-eabi-addr2line")
    parser.add_argument("--objdump", default="arm-none-eabi-objdump")
    args = parser.parse_args()

    values: dict[str, int] = {}
    with open(args.log, encoding="utf-8", errors="replace") as handle:
        for line in handle:
            match = re.match(r"FRAME_(PC|LR)=(0x[0-9A-Fa-f]+)", line.strip())
            if match:
                values[match.group(1)] = int(match.group(2), 16)

    if not values:
        print("no FRAME_PC/FRAME_LR found", file=sys.stderr)
        return 1

    print(f"SYMBOLIZE_ELF={args.elf}")
    for name in ("PC", "LR"):
        if name not in values:
            continue
        raw = values[name]
        lookup = raw & ~1
        run([
            args.addr2line,
            "-f",
            "-C",
            "-s",
            "-e",
            args.elf,
            hex(lookup),
        ])

    pc = values.get("PC")
    if pc is not None:
        lookup = pc & ~1
        start = max(0, lookup - 16)
        stop = lookup + 12
        run([
            args.objdump,
            "-d",
            "--start-address",
            hex(start),
            "--stop-address",
            hex(stop),
            args.elf,
        ])

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
