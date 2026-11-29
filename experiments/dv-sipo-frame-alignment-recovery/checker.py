#!/usr/bin/env python3
"""Compare one DUT's completion events against the independent reference."""

import argparse
from pathlib import Path


def parse_expected(path):
    events = {}
    summary = ""
    for line in path.read_text(encoding="ascii").splitlines():
        if line.startswith("EXPECT,"):
            _, cycle, data = line.split(",")
            events[int(cycle)] = data.lower()
        elif line.startswith("REF_SUMMARY"):
            summary = line
    return events, summary


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("expected", type=Path)
    parser.add_argument("simulation", type=Path)
    parser.add_argument("--side", choices=("good", "fault"), required=True)
    args = parser.parse_args()
    expected, ref_summary = parse_expected(args.expected)
    index = 2 if args.side == "good" else 4
    actual = {}
    cycles = 0
    for line in args.simulation.read_text(encoding="ascii").splitlines():
        if line.startswith("OBS,"):
            fields = line.split(",")
            cycle = int(fields[1])
            cycles += 1
            if int(fields[index]):
                actual[cycle] = fields[index + 1].lower()

    mismatches = []
    for cycle in sorted(set(expected) | set(actual)):
        if cycle not in actual:
            mismatches.append(f"MISMATCH side={args.side} kind=missing cycle={cycle} "
                              f"expected={expected[cycle]} actual=none")
        elif cycle not in expected:
            mismatches.append(f"MISMATCH side={args.side} kind=unexpected cycle={cycle} "
                              f"expected=none actual={actual[cycle]}")
        elif expected[cycle] != actual[cycle]:
            mismatches.append(f"MISMATCH side={args.side} kind=data cycle={cycle} "
                              f"expected={expected[cycle]} actual={actual[cycle]}")
    for mismatch in mismatches:
        print(mismatch)
    print(ref_summary)
    print(f"CHECK side={args.side} cycles={cycles} expected_accept={len(expected)} "
          f"actual_accept={len(actual)} mismatches={len(mismatches)}")
    if mismatches:
        print(f"RESULT FAIL side={args.side} mismatches={len(mismatches)}")
        raise SystemExit(1)
    print(f"RESULT PASS side={args.side} mismatches=0")


if __name__ == "__main__":
    main()
