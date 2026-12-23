#!/usr/bin/env python3
"""Summarize ngspice wrdata files without modifying the simulated samples."""

import csv
import re
import sys
from pathlib import Path


def read_sweep(path):
    rows = []
    for line in Path(path).read_text().splitlines():
        fields = line.replace(",", " ").split()
        if len(fields) < 2:
            continue
        try:
            values = [float(item) for item in fields]
        except ValueError:
            continue
        rows.append((values[0], values[-1]))
    rows.sort()
    if len(rows) < 2:
        raise ValueError(f"not enough numeric samples in {path}")
    return rows


def current_at(rows, target_v):
    for (v0, i0), (v1, i1) in zip(rows, rows[1:]):
        if v0 <= target_v <= v1:
            if v1 == v0:
                return i0
            fraction = (target_v - v0) / (v1 - v0)
            return i0 + fraction * (i1 - i0)
    raise ValueError(f"voltage {target_v} outside sweep range")


def voltage_at_current(rows, target_i):
    forward = [(v, i) for v, i in rows if v >= 0 and i > 0]
    for (v0, i0), (v1, i1) in zip(forward, forward[1:]):
        if i0 <= target_i <= i1:
            if i1 == i0:
                return v0
            fraction = (target_i - i0) / (i1 - i0)
            return v0 + fraction * (v1 - v0)
    raise ValueError(f"current {target_i} outside forward sweep range")


def main(paths):
    records = []
    for path in paths:
        source = Path(path)
        match = re.search(r"iv-(\d+)\.csv$", source.name)
        if not match:
            raise ValueError("expected file name like iv-25.csv")
        temperature = int(match.group(1))
        rows = read_sweep(source)
        record = {
            "temp_C": temperature,
            "points": len(rows),
            "V_at_1mA_V": voltage_at_current(rows, 1e-3),
            "V_at_10mA_V": voltage_at_current(rows, 10e-3),
            "I_rev_-5V_A": current_at(rows, -5.0),
            "I_0.5V_A": current_at(rows, 0.5),
            "I_0.7V_A": current_at(rows, 0.7),
            "I_0.9V_A": current_at(rows, 0.9),
            "I_1.2V_A": current_at(rows, 1.2),
        }
        records.append(record)

    fields = list(records[0])
    output = Path(paths[0]).parent / "key-points.csv"
    with output.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        writer.writerows(records)

    print(",".join(fields))
    for record in records:
        print(",".join(str(record[field]) for field in fields))
    for record in records:
        print(
            f"T={record['temp_C']} C: "
            f"V(1mA)={record['V_at_1mA_V']:.6f} V, "
            f"V(10mA)={record['V_at_10mA_V']:.6f} V, "
            f"I(-5V)={record['I_rev_-5V_A']:.6e} A, "
            f"I(0.7V)={record['I_0.7V_A']:.6e} A"
        )


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("usage: python3 summarize.py results/iv-25.csv results/iv-75.csv")
    main(sys.argv[1:])
