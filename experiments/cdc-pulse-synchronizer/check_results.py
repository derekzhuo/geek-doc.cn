#!/usr/bin/env python3
"""Independently check the recorded source, sampling and receiver counts."""

import re
import sys
from collections import defaultdict
from pathlib import Path

SUMMARY_RE = re.compile(
    r"MATRIX_SUMMARY b_period_ns=(\d+) gap_ns=(\d+) sent=(\d+) "
    r"direct=(\d+) raw_sync=(\d+) toggle=(\d+) "
    r"raw_width_errors=(\d+) toggle_width_errors=(\d+)"
)
SRC_RE = re.compile(
    r"SRC_EVENT b_period=(\d+) gap_ns=(\d+) index=(\d+) time=(\d+)"
)
DIRECT_RE = re.compile(
    r"DIRECT_RX b_period=(\d+) gap_ns=(\d+) index=(\d+) time=(\d+)"
)
WIDTH_RE = re.compile(
    r"WIDTH_RESULT b_period_ns=40 phase_ns=(\d+) hold_cycles=(\d+) "
    r"hold_ns=(\d+) rx=(\d+)"
)
HANDSHAKE_RE = re.compile(
    r"HANDSHAKE_SUMMARY sent_attempts=4 accepted=(\d+) rejected=(\d+) "
    r"rx=(\d+) hold_checks=(\d+) hold_violations=(\d+) "
    r"rx_width_errors=(\d+)"
)

MATRIX_GOLDEN = {
    (20, 20): ((0, 0, 8, 0, 7), [1, 2, 3, 4, 5, 6, 7, 8]),
    (20, 80): ((0, 0, 8, 0, 0), [1, 2, 3, 4, 5, 6, 7, 8]),
    (20, 200): ((0, 0, 8, 0, 0), [1, 2, 3, 4, 5, 6, 7, 8]),
    (30, 20): ((3, 3, 4, 0, 1), [2, 3, 5, 6, 8]),
    (30, 80): ((3, 3, 8, 0, 0), [2, 3, 5, 6, 8]),
    (30, 200): ((3, 3, 8, 0, 0), [2, 3, 5, 6, 8]),
    (40, 20): ((4, 1, 0, 0, 0), [2, 4, 6, 8]),
    (40, 80): ((8, 8, 8, 0, 0), []),
    (40, 200): ((8, 8, 8, 0, 0), []),
}

WIDTH_RX_GOLDEN = {
    1: (0, 0, 0, 1, 1, 1),
    4: (0, 0, 0, 1, 1, 1),
    7: (1, 1, 1, 1, 1, 1),
    10: (1, 1, 1, 1, 1, 1),
    13: (1, 1, 1, 1, 1, 1),
    16: (0, 1, 1, 1, 1, 1),
    19: (0, 1, 1, 1, 1, 1),
    22: (0, 1, 1, 1, 1, 1),
}

assertions = 0
errors = []


def check(condition, message):
    global assertions
    assertions += 1
    if not condition:
        errors.append(message)


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: check_results.py results/run.log", file=sys.stderr)
        return 2

    text = Path(sys.argv[1]).read_text(encoding="utf-8")
    rows = {}
    for match in SUMMARY_RE.finditer(text):
        b, gap, sent, direct, raw, toggle, raw_we, toggle_we = map(
            int, match.groups()
        )
        rows[(b, gap, sent)] = {
            "direct": direct,
            "raw": raw,
            "toggle": toggle,
            "raw_we": raw_we,
            "toggle_we": toggle_we,
        }

    source_indices = defaultdict(list)
    direct_indices = defaultdict(list)
    for match in SRC_RE.finditer(text):
        b, gap, index, _ = map(int, match.groups())
        source_indices[(b, gap)].append(index)
    for match in DIRECT_RE.finditer(text):
        b, gap, index, _ = map(int, match.groups())
        direct_indices[(b, gap)].append(index)

    expected = {(b, gap) for b in (20, 30, 40) for gap in (20, 80, 200)}
    actual = {(b, gap) for b, gap, sent in rows if sent == 8}
    check(actual == expected, f"matrix cases mismatch: {sorted(actual)}")

    print("B_ns gap_ns sent direct raw_sync toggle missing_indices")
    for b, gap in sorted(expected):
        row = rows.get((b, gap, 8))
        check(row is not None, f"missing matrix row: {(b, gap)}")
        if row is None:
            continue

        golden_counts, expected_missing = MATRIX_GOLDEN[(b, gap)]
        actual_counts = (
            row["direct"], row["raw"], row["toggle"],
            row["raw_we"], row["toggle_we"],
        )
        check(actual_counts == golden_counts,
              f"matrix count mismatch: {(b, gap)} {actual_counts}")
        check(source_indices[(b, gap)] == list(range(1, 9)),
              f"source event sequence mismatch: {(b, gap)}")

        expected_direct = [
            index for index in range(1, 9) if index not in expected_missing
        ]
        check(direct_indices[(b, gap)] == expected_direct,
              f"direct sample index mismatch: {(b, gap)} "
              f"{direct_indices[(b, gap)]}")

        missing = sorted(set(source_indices[(b, gap)]) - set(direct_indices[(b, gap)]))
        check(missing == expected_missing,
              f"missing-index mismatch: {(b, gap)} {missing}")
        print(
            f"{b:4d} {gap:6d}    8 {row['direct']:6d} {row['raw']:8d} "
            f"{row['toggle']:6d} {missing}"
        )

    check(any(rows.get((b, gap, 8), {}).get("direct", 8) < 8
              for b, gap in expected),
          "no deterministic narrow-pulse miss in matrix")

    dense = rows.get((40, 10, 12))
    check(dense is not None, "dense toggle case missing")
    if dense is not None:
        dense_counts = (
            dense["direct"], dense["raw"], dense["toggle"],
            dense["raw_we"], dense["toggle_we"],
        )
        check(dense_counts == (3, 1, 0, 0, 0),
              f"dense toggle count mismatch: {dense_counts}")
        check(source_indices[(40, 10)] == list(range(1, 13)),
              "dense source event sequence mismatch")
        check(direct_indices[(40, 10)] == [1, 5, 9],
              f"dense direct sample index mismatch: {direct_indices[(40, 10)]}")
        print(f"DENSE sent=12 toggle={dense['toggle']} (fewer than sent)")

    width = defaultdict(dict)
    for match in WIDTH_RE.finditer(text):
        phase, cycles, hold_ns, rx = map(int, match.groups())
        check(hold_ns == cycles * 10,
              f"width accounting mismatch: {match.groups()}")
        golden_rx = WIDTH_RX_GOLDEN.get(phase)
        check(
            golden_rx is not None and 1 <= cycles <= 6
            and rx == golden_rx[cycles - 1],
            f"width receive mismatch: {match.groups()}",
        )
        width[cycles][phase] = rx

    check(len(width) == 6 and all(len(width[h]) == 8 for h in range(1, 7)),
          "width phase matrix incomplete")
    width_totals = {}
    for h in range(1, 7):
        width_totals[h] = sum(width[h].values())
        print(f"WIDTH hold_ns={h * 10:2d} captured_phases={width_totals[h]}/8")
    expected_totals = [3, 6, 6, 8, 8, 8]
    check([width_totals.get(h) for h in range(1, 7)] == expected_totals,
          f"width capture totals mismatch: {width_totals}")

    handshake = HANDSHAKE_RE.search(text)
    check(handshake is not None, "handshake summary missing")
    if handshake is not None:
        accepted, rejected, rx, checks, violations, width_errors = map(
            int, handshake.groups()
        )
        print(
            f"HANDSHAKE accepted={accepted} rejected={rejected} rx={rx} "
            f"hold_checks={checks} violations={violations} "
            f"rx_width_errors={width_errors}"
        )
        check((accepted, rejected, rx, checks, violations, width_errors)
              == (3, 1, 3, 39, 0, 0),
              "handshake count, hold or width mismatch")

    print(f"CHECK_ASSERTIONS total={assertions} failed={len(errors)}")
    if errors:
        for error in errors:
            print(f"CHECK_FAIL {error}", file=sys.stderr)
        return 1

    print("CHECK_PASS matrix, dense collapse, width phases and handshake")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
