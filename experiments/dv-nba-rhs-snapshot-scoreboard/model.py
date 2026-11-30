#!/usr/bin/env python3
"""Independent transaction-level model and log checker for the three-stage pipe."""

import argparse
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent
INPUTS = [0x11, 0x22, 0x33, 0x44, 0x55, 0x66]


def reference_states():
    s1 = s2 = s3 = 0
    states = []
    for cycle, din in enumerate(INPUTS, start=1):
        old = (s1, s2, s3)
        rhs = (din, s1, s2)
        s1, s2, s3 = rhs
        states.append({
            "cycle": cycle,
            "time": 15 + 10 * (cycle - 1),
            "rhs": rhs,
            "old": old,
            "new": (s1, s2, s3),
        })
    return states


def write_vectors():
    vector_dir = ROOT / "vectors"
    vector_dir.mkdir(exist_ok=True)
    (vector_dir / "stimulus.mem").write_text(
        "".join(f"{value:02x}\n" for value in INPUTS), encoding="ascii"
    )
    (vector_dir / "expected.mem").write_text(
        "".join(
            f"{state['new'][0]:02x}{state['new'][1]:02x}{state['new'][2]:02x}\n"
            for state in reference_states()
        ),
        encoding="ascii",
    )
    print("REFERENCE_VECTORS cycles=6 inputs=11,22,33,44,55,66 stages=3")


def parse_rows(text, keyword):
    rows = {}
    pattern = re.compile(rf"^{keyword} (.*)$", re.MULTILINE)
    for match in pattern.finditer(text):
        fields = dict(re.findall(r"(\w+)=([0-9a-fA-F]+)", match.group(1)))
        cycle = int(fields["cycle"])
        if cycle in rows:
            raise ValueError(f"duplicate {keyword} row for cycle {cycle}")
        rows[cycle] = fields
    return rows


def hex_field(row, name):
    return int(row[name], 16)


def verify_normal_log(path):
    text = Path(path).read_text(encoding="utf-8")
    active = parse_rows(text, "ACTIVE")
    nba = parse_rows(text, "NBA")
    states = reference_states()
    if len(active) != 6 or len(nba) != 6:
        raise ValueError(f"expected six ACTIVE and NBA rows, got {len(active)} and {len(nba)}")

    comparisons = 0
    for state in states:
        cycle = state["cycle"]
        a = active[cycle]
        n = nba[cycle]
        if int(a["time"]) != state["time"] or int(n["time"]) != state["time"]:
            raise ValueError(f"time mismatch at cycle {cycle}")
        actual_rhs = tuple(hex_field(a, name) for name in ("rhs_din", "rhs_s1", "rhs_s2"))
        actual_old = tuple(hex_field(a, name) for name in ("old_s1", "old_s2", "old_s3"))
        actual_new = tuple(hex_field(n, name) for name in ("new_s1", "new_s2", "new_s3"))
        for label, actual, expected in (
            ("RHS", actual_rhs, state["rhs"]),
            ("active", actual_old, state["old"]),
            ("NBA", actual_new, state["new"]),
        ):
            comparisons += len(expected)
            if actual != expected:
                raise ValueError(
                    f"{label} mismatch at cycle {cycle}: actual={actual} expected={expected}"
                )
    if "SCOREBOARD_PASS checks=18 failures=0 sample=after_nba" not in text:
        raise ValueError("normal scoreboard summary is missing or unexpected")
    print(
        "REFERENCE_PASS cycles=6 active_rows=6 nba_rows=6 "
        f"value_comparisons={comparisons} scoreboard_checks=18"
    )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--write-vectors", action="store_true")
    parser.add_argument("--verify-normal", type=Path)
    args = parser.parse_args()
    if args.write_vectors:
        write_vectors()
    if args.verify_normal:
        verify_normal_log(args.verify_normal)
    if not args.write_vectors and not args.verify_normal:
        parser.error("choose --write-vectors or --verify-normal")


if __name__ == "__main__":
    main()
