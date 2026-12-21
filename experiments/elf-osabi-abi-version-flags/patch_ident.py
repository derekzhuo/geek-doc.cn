#!/usr/bin/env python3
"""Create a static-analysis-only copy with two e_ident bytes changed."""

import argparse
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source")
    parser.add_argument("output")
    parser.add_argument("--osabi", type=int, required=True)
    parser.add_argument("--abiversion", type=int, required=True)
    args = parser.parse_args()

    if not (0 <= args.osabi <= 255 and 0 <= args.abiversion <= 255):
        raise SystemExit("OSABI and ABI version must be single-byte values")

    data = bytearray(Path(args.source).read_bytes())
    if data[:4] != b"\x7fELF":
        raise SystemExit("source is not an ELF file")
    data[7] = args.osabi
    data[8] = args.abiversion
    Path(args.output).write_bytes(data)
    Path(args.output).chmod(0o600)
    print(
        f"created {args.output}: EI_OSABI={args.osabi}, "
        f"EI_ABIVERSION={args.abiversion}; static reading only, do not execute"
    )


if __name__ == "__main__":
    main()
