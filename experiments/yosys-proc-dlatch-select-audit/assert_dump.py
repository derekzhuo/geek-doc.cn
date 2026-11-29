#!/usr/bin/env python3
"""Assert the observable ports of the single selected $dlatch in an RTLIL cone dump."""

import re
import sys
from pathlib import Path


def fail(message: str) -> None:
    print(f"ASSERT FAIL: {message}")
    raise SystemExit(1)


if len(sys.argv) != 2:
    fail("usage: assert_dump.py <rtlil-cone-dump>")

text = Path(sys.argv[1]).read_text(encoding="utf-8")
parent = {}


def find(net: str) -> str:
    parent.setdefault(net, net)
    if parent[net] != net:
        parent[net] = find(parent[net])
    return parent[net]


def union(left: str, right: str) -> None:
    left_root, right_root = find(left), find(right)
    if left_root != right_root:
        parent[right_root] = left_root


width = None
ports = {}
dlatch_count = 0
current_cell = None

for line in text.splitlines():
    cell_match = re.match(r"^\s*cell\s+(\S+)\s+(\S+)\s*$", line)
    if cell_match:
        current_cell = cell_match.group(1)
        if current_cell == "$dlatch":
            dlatch_count += 1
        continue

    if current_cell is not None:
        if line.strip() == "end":
            current_cell = None
            continue
        if current_cell == "$dlatch":
            width_match = re.match(r"^\s*parameter\s+\\WIDTH\s+(\d+)\s*$", line)
            if width_match:
                width = int(width_match.group(1))
            port_match = re.match(r"^\s*connect\s+\\([A-Z]+)\s+(\S+)\s*$", line)
            if port_match:
                ports[port_match.group(1)] = port_match.group(2)
        continue

    alias_match = re.match(r"^\s*connect\s+(\S+)\s+(\S+)\s*$", line)
    if alias_match:
        union(alias_match.group(1), alias_match.group(2))

if dlatch_count != 1:
    fail(f"expected one $dlatch, found {dlatch_count}")
print("ASSERT selected $dlatch count=1 PASS")

if width != 4:
    fail(f"WIDTH expected 4, found {width}")
print("ASSERT WIDTH=4 PASS")

if ports.get("Q") != r"\data_o":
    fail(f"Q expected \\data_o, found {ports.get('Q')}")
print(r"ASSERT Q=\data_o PASS")

for port, expected in (("D", r"\data_i"), ("EN", r"\req")):
    actual = ports.get(port)
    if actual is None:
        fail(f"{port} is missing")
    if actual != expected and find(actual) != find(expected):
        fail(f"{port} expected alias of {expected}, found {actual}")
    print(f"ASSERT {port}={expected} PASS (resolved from {actual})")

print("DUMP_ASSERTIONS: PASS")
