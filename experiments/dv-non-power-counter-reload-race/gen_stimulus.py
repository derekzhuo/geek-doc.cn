#!/usr/bin/env python3
"""Generate interface-only stimuli and expectations for a synchronous mod-10 counter."""

import sys
from itertools import product
from pathlib import Path

DIRECTED = [
    # rst, load, en, load_value
    (1, 1, 1, 7),
    (0, 1, 0, 9),
    (0, 0, 1, 9),
    (0, 0, 0, 3),
    (0, 1, 1, 3),
    (0, 0, 1, 3),
    (0, 1, 1, 15),
    (0, 0, 1, 15),
    (1, 1, 1, 8),
]


def next_count(current, rst, load, en, load_value):
    """Reference state transition; current comes only from this model's history."""
    if rst:
        return 0
    if load:
        return load_value if load_value <= 9 else 0
    if en:
        if current < 9:
            return current + 1
        return 0
    return current


def generate(output_path):
    rows = []
    expected = 0
    cycle = 0

    def emit(case_id, step, rst, load, en, load_value, target):
        nonlocal expected, cycle
        before = expected
        expected = next_count(expected, rst, load, en, load_value)
        rows.append(
            f"{cycle} {case_id} {step} {rst} {load} {en} "
            f"{load_value} {expected} {target} {before}"
        )
        cycle += 1

    for rst, load, en, load_value in DIRECTED:
        emit(-1, 3, rst, load, en, load_value, 0)

    case_id = 0
    for initial, load_value, control in product(range(10), range(16), range(8)):
        rst = (control >> 2) & 1
        load = (control >> 1) & 1
        en = control & 1
        emit(case_id, 0, 1, 0, 0, 0, 0)
        emit(case_id, 1, 0, 1, 0, initial, 0)
        emit(case_id, 2, rst, load, en, load_value, 1)
        case_id += 1

    Path(output_path).write_text("\n".join(rows) + "\n", encoding="ascii")
    print(
        f"VECTOR_SUMMARY cycles={cycle} directed={len(DIRECTED)} "
        f"target={case_id} initial_states=10 load_values=16 controls=8"
    )


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: python3 gen_stimulus.py <output-vector-file>")
    generate(sys.argv[1])
