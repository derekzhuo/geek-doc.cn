#!/usr/bin/env python3
"""Decode QEMU PCI Type 1 bridge bus numbers and address windows.

Input is a guest serial log containing lines prefixed by ``PB002_DEV ``.
The script only decodes values already captured; it never touches PCI config
space itself. No third-party Python packages are required.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

PREFIX = "PB002_DEV "


def hx(value: str) -> int:
    return int(value, 16)


def fmt_addr(value: int, width: int = 8) -> str:
    return f"0x{value:0{width}x}"


def fmt_size(size: int) -> str:
    if size < 0:
        return "disabled"
    if size >= 1 << 30:
        return f"{size / (1 << 30):.2f} GiB"
    if size >= 1 << 20:
        return f"{size / (1 << 20):.2f} MiB"
    if size >= 1 << 10:
        return f"{size / (1 << 10):.1f} KiB"
    return f"{size} B"


def decode_io(rec: dict) -> tuple[int, int, str]:
    base_reg = hx(rec["io_base"])
    limit_reg = hx(rec["io_limit"])
    base_hi = hx(rec["io_base_hi"])
    limit_hi = hx(rec["io_limit_hi"])
    is32 = (base_reg & 0x0F) == 0x01
    if is32:
        base = (base_hi << 16) | ((base_reg & 0xF0) << 8)
        limit = (limit_hi << 16) | ((limit_reg & 0xF0) << 8) | 0x0FFF
        width = "32-bit"
    else:
        base = (base_reg & 0xF0) << 8
        limit = ((limit_reg & 0xF0) << 8) | 0x0FFF
        width = "16-bit"
    return base, limit, width


def decode_mem(rec: dict, pref: bool) -> tuple[int, int, str]:
    if pref:
        base_reg = hx(rec["pf_base"])
        limit_reg = hx(rec["pf_limit"])
        is64 = (base_reg & 0x0F) == 0x01
        base_hi = hx(rec["pf_base_hi"]) if is64 else 0
        limit_hi = hx(rec["pf_limit_hi"]) if is64 else 0
        base = (base_hi << 32) | ((base_reg & 0xFFF0) << 16)
        limit = (limit_hi << 32) | ((limit_reg & 0xFFF0) << 16) | 0xFFFFF
        width = "64-bit" if is64 else "32-bit"
    else:
        base_reg = hx(rec["mem_base"])
        limit_reg = hx(rec["mem_limit"])
        base = (base_reg & 0xFFF0) << 16
        limit = ((limit_reg & 0xFFF0) << 16) | 0xFFFFF
        width = "32-bit"
    return base, limit, width


def window_text(base: int, limit: int, width: str) -> str:
    if base > limit:
        return f"disabled (base {fmt_addr(base)} > limit {fmt_addr(limit)})"
    size = limit - base + 1
    return f"{fmt_addr(base)}-{fmt_addr(limit)} {width} size={fmt_size(size)}"


def parse_records(text: str) -> list[dict]:
    records = []
    for line in text.splitlines():
        if line.startswith(PREFIX):
            records.append(json.loads(line[len(PREFIX):]))
    return records


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("log", nargs="?", help="guest log; stdin if omitted")
    args = parser.parse_args()

    text = Path(args.log).read_text(encoding="utf-8", errors="replace") if args.log else sys.stdin.read()
    records = parse_records(text)
    if not records:
        print("No PB002_DEV records found", file=sys.stderr)
        return 2

    bridges = []
    for rec in records:
        bdf = rec["bdf"]
        if rec["header_type"] != "0x01":
            role = "host bridge" if rec["class"] == "0x060000" else "endpoint"
            print(f"{bdf} {role} class={rec['class']} header={rec['header_type']} "
                  f"vendor:device={rec['vendor']}:{rec['device']} command={rec['command']}")
            continue

        primary = hx(rec["primary"])
        secondary = hx(rec["secondary"])
        subordinate = hx(rec["subordinate"])
        bridges.append(rec)
        print(f"{bdf} PCI-PCI bridge class={rec['class']} "
              f"P/S/S={primary:02x}/{secondary:02x}/{subordinate:02x} "
              f"sec_latency={hx(rec['secondary_latency']):02x} command={rec['command']}")
        print(f"  RAW 0x18={rec['cfg18_dword']} 0x1c={rec['cfg1c_dword']} "
              f"0x20={rec['cfg20_dword']} 0x24={rec['cfg24_dword']}")
        print(f"  RAW 0x28={rec['cfg28_dword']} 0x2c={rec['cfg2c_dword']} "
              f"0x30={rec['cfg30_dword']}")

        io_base, io_limit, io_width = decode_io(rec)
        print(f"  IO   raw base={rec['io_base']} limit={rec['io_limit']} "
              f"hi={rec['io_base_hi']}/{rec['io_limit_hi']} -> "
              f"{window_text(io_base, io_limit, io_width)}")

        mem_base, mem_limit, mem_width = decode_mem(rec, pref=False)
        print(f"  MEM  raw base={rec['mem_base']} limit={rec['mem_limit']} -> "
              f"{window_text(mem_base, mem_limit, mem_width)}")

        pf_base, pf_limit, pf_width = decode_mem(rec, pref=True)
        print(f"  PF   raw base={rec['pf_base']} limit={rec['pf_limit']} "
              f"hi={rec['pf_base_hi']}/{rec['pf_limit_hi']} -> "
              f"{window_text(pf_base, pf_limit, pf_width)}")

        if not (primary <= secondary <= subordinate):
            print("  WARN: expected primary <= secondary <= subordinate")

    # Check that each child bridge's downstream bus range is contained by its
    # nearest upstream bridge. This uses bus numbers, not address-window data.
    for child in bridges:
        child_secondary = hx(child["secondary"])
        candidates = []
        for parent in bridges:
            if parent is child:
                continue
            if hx(parent["secondary"]) <= child_secondary <= hx(parent["subordinate"]):
                candidates.append(parent)
        if candidates:
            parent = max(candidates, key=lambda r: hx(r["secondary"]))
            print(f"TREE {child['bdf']} is below {parent['bdf']} by bus-number containment")
        else:
            print(f"TREE {child['bdf']} has no captured parent bridge; root bus 00 is implicit")

    print(f"DECODE_OK devices={len(records)} bridges={len(bridges)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
