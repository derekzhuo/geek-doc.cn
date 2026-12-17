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
    direct_indices = defaultdict(set)
    for match in SRC_RE.finditer(text):
        b, gap, index, _ = map(int, match.groups())
        source_indices[(b, gap)].append(index)
    for match in DIRECT_RE.finditer(text):
        b, gap, index, _ = map(int, match.groups())
        direct_indices[(b, gap)].add(index)

    expected = {(b, gap) for b in (20, 30, 40) for gap in (20, 80, 200)}
    actual = {(b, gap) for b, gap, sent in rows if sent == 8}
    check(actual == expected, f"matrix cases mismatch: {sorted(actual)}")

    print("B_ns gap_ns sent direct raw_sync toggle missing_indices")
    for b, gap in sorted(expected):
        row = rows.get((b, gap, 8))
        check(row is not None, f"missing matrix row: {(b, gap)}")
        if row is None:
            continue

        check(len(source_indices[(b, gap)]) == 8,
              f"source event count mismatch: {(b, gap)}")
        check(row["direct"] == len(direct_indices[(b, gap)]),
              f"direct sample/index accounting mismatch: {(b, gap)}")
        check(row["raw"] <= row["direct"],
              f"raw sync exceeds direct samples: {(b, gap)}")
        check(gap not in (80, 200) or row["raw"] == row["direct"],
              f"raw sync/direct mismatch at safe spacing: {(b, gap)}")
        check(row["raw_we"] == 0, f"raw event width error: {(b, gap)}")
        check(gap not in (80, 200) or row["toggle_we"] == 0,
              f"toggle repeated event at safe spacing: {(b, gap)}")

        missing = sorted(set(source_indices[(b, gap)]) - direct_indices[(b, gap)])
        check(len(missing) == 8 - row["direct"],
              f"missing-index accounting mismatch: {(b, gap)}")
        check(gap not in (80, 200) or row["toggle"] == 8,
              f"safe-spacing toggle loss: {(b, gap)}")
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
        check(0 <= dense["toggle"] < 12,
              f"dense toggle did not collapse: {dense}")
        print(f"DENSE sent=12 toggle={dense['toggle']} (fewer than sent)")

    width = defaultdict(dict)
    for match in WIDTH_RE.finditer(text):
        phase, cycles, hold_ns, rx = map(int, match.groups())
        check(hold_ns == cycles * 10,
              f"width accounting mismatch: {match.groups()}")
        width[cycles][phase] = rx

    check(len(width) == 6 and all(len(width[h]) == 8 for h in range(1, 7)),
          "width phase matrix incomplete")
    width_totals = {}
    for h in range(1, 7):
        width_totals[h] = sum(width[h].values())
        print(f"WIDTH hold_ns={h * 10:2d} captured_phases={width_totals[h]}/8")
    check(width_totals.get(5) == 8 and width_totals.get(6) == 8,
          "50/60 ns stretch did not cover all eight phases")
    check(width_totals.get(1, 8) < 8,
          "10 ns stretch unexpectedly captured every phase")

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
        check((accepted, rejected, rx) == (3, 1, 3),
              "handshake acceptance/rejection count mismatch")
        check(checks > 0 and violations == 0 and width_errors == 0,
              "handshake stability/duplicate check failed")

    print(f"CHECK_ASSERTIONS total={assertions} failed={len(errors)}")
    if errors:
        for error in errors:
            print(f"CHECK_FAIL {error}", file=sys.stderr)
        return 1

    print("CHECK_PASS matrix, dense collapse, width phases and handshake")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
