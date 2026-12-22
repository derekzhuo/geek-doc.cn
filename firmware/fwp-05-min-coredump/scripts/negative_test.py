#!/usr/bin/env python3
"""Mutate a valid dump and require the parser to reject each damaged copy."""

import argparse
import struct
import subprocess
import sys
import tempfile
from pathlib import Path


def run_case(parser, dump_path, elf, name, data, expected_reason, workdir):
    path = workdir / f"{name}.bin"
    path.write_bytes(data)
    cmd = [sys.executable, str(parser), "--file", str(path)]
    if elf:
        cmd.extend(["--elf", str(elf)])
    proc = subprocess.run(cmd, text=True, capture_output=True, check=False)
    output = (proc.stdout + proc.stderr).strip()
    accepted = proc.returncode != 0 and f"REASON={expected_reason}" in output
    status = "PASS" if accepted else "FAIL"
    print(
        f"NEGATIVE_CASE={name} {status} expected_reason={expected_reason} "
        f"rc={proc.returncode} output={output}"
    )
    return accepted


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--parser", type=Path, required=True)
    parser.add_argument("--dump", type=Path, required=True)
    parser.add_argument("--elf", type=Path)
    args = parser.parse_args()

    original = args.dump.read_bytes()
    cases = []

    damaged = bytearray(original)
    damaged[128] ^= 0x01
    cases.append(("crc-one-byte", bytes(damaged), "CRC_MISMATCH"))

    cases.append(("truncated-16", original[:-16], "TRUNCATED"))

    damaged = bytearray(original)
    damaged[0] ^= 0x01
    cases.append(("bad-magic", bytes(damaged), "BAD_MAGIC"))

    damaged = bytearray(original)
    declared = struct.unpack_from("<I", damaged, 8)[0]
    struct.pack_into("<I", damaged, 8, declared - 4)
    cases.append(("bad-length", bytes(damaged), "LENGTH_MISMATCH"))

    cases.append(("short-header", original[:11], "TRUNCATED_HEADER"))

    with tempfile.TemporaryDirectory(prefix="fwp5-negative-") as tmp:
        workdir = Path(tmp)
        results = [
            run_case(args.parser, args.dump, args.elf, name, data, reason, workdir)
            for name, data, reason in cases
        ]

    passed = sum(results)
    print(f"NEGATIVE_SUMMARY={passed}/{len(results)} passed")
    return 0 if passed == len(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
