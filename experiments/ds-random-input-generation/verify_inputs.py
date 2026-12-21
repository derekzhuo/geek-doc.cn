#!/usr/bin/env python3
"""Independently verify dataset hashes, ordering, and query positions."""

import argparse
import collections
import hashlib
import json
import struct
from pathlib import Path


def read_u32(path):
    data = path.read_bytes()
    if len(data) % 4:
        raise AssertionError(f"unaligned file: {path}")
    return list(struct.unpack("<%dI" % (len(data) // 4), data)), hashlib.sha256(data).hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--data-dir", type=Path, required=True)
    args = parser.parse_args()
    manifest = json.loads((args.data_dir / "manifest.json").read_text())
    datasets = {}
    for name, expected in manifest["distributions"].items():
        values, digest = read_u32(args.data_dir / f"{name}.u32")
        assert len(values) == expected["n"], name
        assert digest == expected["sha256"], f"SHA-256 mismatch: {name}"
        assert len(set(values)) == expected["distinct_keys"], name
        datasets[name] = values
        print(f"VERIFY {name} sha256=OK n={len(values)}")

    uniform_counter = collections.Counter(datasets["uniform"])
    assert collections.Counter(datasets["sorted"]) == uniform_counter
    assert collections.Counter(datasets["reverse"]) == uniform_counter
    assert datasets["sorted"] == sorted(datasets["uniform"])
    assert datasets["reverse"] == sorted(datasets["uniform"], reverse=True)
    print("VERIFY sorted/reverse share the uniform multiset and exact order")

    positions, digest = read_u32(args.data_dir / "query_positions.u32")
    assert digest == manifest["query_positions"]["sha256"]
    assert len(positions) == manifest["query_positions"]["count"]
    assert len(set(positions)) == len(positions), "query positions repeat"
    assert all(position < manifest["n"] for position in positions)
    print(f"VERIFY query positions unique, in range, count={len(positions)}")
    print("PASS all input checks")


if __name__ == "__main__":
    main()
