#!/usr/bin/env python3
"""Generate dense 64-bit word hex for RM1 testbench $readmemh, and convert
raw QEMU signature dumps to the same 64-bit hex-word format."""
import struct
import sys
from pathlib import Path

RAM_SIZE = 128 * 1024  # 0x80000000..0x8001FFFF


def bin_to_hex_words(bin_path: Path, hex_path: Path, size: int = RAM_SIZE):
    raw = bin_path.read_bytes()
    assert len(raw) <= size, f"firmware too large: {len(raw)} > {size}"
    raw = raw.ljust(size, b"\x00")
    words = struct.unpack("<" + "Q" * (size // 8), raw)
    hex_path.write_text("".join(f"{w:016x}\n" for w in words))
    print(f"gen_hex: {bin_path} ({len(bin_path.read_bytes())} bytes) -> "
          f"{hex_path} ({len(words)} words)")


def raw_to_hex_words(raw_path: Path, hex_path: Path):
    raw = raw_path.read_bytes()
    assert len(raw) % 8 == 0, "signature dump must be 8-byte aligned"
    words = struct.unpack("<" + "Q" * (len(raw) // 8), raw)
    hex_path.write_text("".join(f"{w:016x}\n" for w in words))
    print(f"gen_hex: {raw_path} ({len(raw)} bytes) -> "
          f"{hex_path} ({len(words)} words)")


if __name__ == "__main__":
    if sys.argv[1] == "firmware":
        bin_to_hex_words(Path(sys.argv[2]), Path(sys.argv[3]))
    elif sys.argv[1] == "signature":
        raw_to_hex_words(Path(sys.argv[2]), Path(sys.argv[3]))
    else:
        raise SystemExit("usage: gen_hex.py firmware|signature <in> <out>")
