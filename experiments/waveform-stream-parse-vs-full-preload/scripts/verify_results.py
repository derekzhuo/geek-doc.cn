#!/usr/bin/env python3
"""Validate process rows, summaries, independent query results and snapshots."""

import argparse
import csv
import json
import sys
from pathlib import Path

from run_matrix import query_plan, read_header, summarize


class Checks:
    def __init__(self):
        self.passed = 0
        self.failures = []

    def check(self, condition, message):
        if condition:
            self.passed += 1
        else:
            self.failures.append(message)


def read_csv(path: Path) -> list[dict]:
    with path.open(newline="", encoding="utf-8") as handle:
        return list(csv.DictReader(handle))


def fnv_mix(value: int, hash_value: int) -> int:
    value &= (1 << 64) - 1
    for _ in range(8):
        hash_value ^= value & 0xff
        hash_value = (hash_value * 1099511628211) & ((1 << 64) - 1)
        value >>= 8
    return hash_value


def independent_oracle(path: Path, queries: list[dict]) -> dict[str, dict]:
    states = {
        row["qid"]: {
            "signal": int(row["signal"]),
            "start": int(row["start_ns"]),
            "end": int(row["end_ns"]),
            "count": 0,
            "hash": 14695981039346656037,
            "first_ts": -1,
            "last_ts": -1,
        }
        for row in queries
    }
    with path.open("r", encoding="ascii") as handle:
        handle.readline()
        for line in handle:
            ts_text, signal_text, value_text = line.rstrip("\n").split(",")
            ts = int(ts_text)
            signal = int(signal_text)
            value = int(value_text)
            for state in states.values():
                if signal != state["signal"] or not (
                    state["start"] <= ts <= state["end"]
                ):
                    continue
                state["count"] += 1
                state["hash"] = fnv_mix(ts, state["hash"])
                state["hash"] = fnv_mix(signal, state["hash"])
                state["hash"] = fnv_mix(value, state["hash"])
                if state["count"] == 1:
                    state["first_ts"] = ts
                state["last_ts"] = ts
    for state in states.values():
        state["hash"] = f"{state['hash']:016x}"
    return states


def validate_raw(raw: Path, oracle_file: Path | None, checks: Checks) -> None:
    metadata = json.loads((raw / "metadata.json").read_text(encoding="utf-8"))
    queries = read_csv(raw / "queries.csv")
    runs = read_csv(raw / "runs.csv")
    summary = read_csv(raw / "summary.csv")
    header = metadata["file"]
    planned = {item["qid"]: item for item in query_plan(header)}

    checks.check(header["sha256_before"] == header["sha256_after"],
                 "input file changed during the matrix")
    checks.check(len(queries) == 4, f"expected four queries, got {len(queries)}")
    checks.check(len(runs) == metadata["rounds"] * len(queries) * 2,
                 "unexpected number of process runs")

    signatures = {}
    for row in runs:
        qid = row["qid"]
        signature = (row["count"], row["hash"], row["first_ts"], row["last_ts"])
        signatures.setdefault(qid, set()).add(signature)
        checks.check(int(row["scanned"]) == header["events"],
                     f"{qid}/{row['mode']} did not scan every event")
        query = next(item for item in queries if item["qid"] == qid)
        if row["mode"] == "full":
            checks.check(int(row["retained"]) == header["events"],
                         f"full mode did not retain all events for {qid}")
        else:
            checks.check(int(row["retained"]) == int(query["count"]),
                         f"stream retention mismatch for {qid}")
    for qid, values in signatures.items():
        checks.check(len(values) == 1, f"A/B or repeated-run result differs for {qid}")

    for row in queries:
        qid = row["qid"]
        plan = planned[qid]
        for field in ("signal", "start_ns", "end_ns"):
            checks.check(int(row[field]) == plan[field],
                         f"query condition changed for {qid}:{field}")
        checks.check(row["modes_match"] == "yes", f"modes_match is not yes for {qid}")
        if qid == "window-5pct":
            expected_count = header["ticks"] // 20
            start_tick = header["ticks"] * 2 // 5
            checks.check(int(row["count"]) == expected_count,
                         "window count does not cover exactly 5% of ticks")
            checks.check(int(row["first_ts"]) == start_tick * header["dt_ns"],
                         "window first timestamp is not the inclusive lower boundary")
            checks.check(int(row["last_ts"]) ==
                         (start_tick + expected_count - 1) * header["dt_ns"],
                         "window last timestamp is not the inclusive upper boundary")
        elif qid == "full-history":
            checks.check(int(row["count"]) == header["ticks"],
                         "full-history target count differs from ticks")
        elif qid in ("missing-signal", "empty-gap"):
            checks.check(int(row["count"]) == 0 and row["first_ts"] == "-1"
                         and row["last_ts"] == "-1",
                         f"negative query {qid} should be empty")

    expected_summary = summarize(runs)
    checks.check(summary == expected_summary,
                 "summary.csv is not the median/range aggregation of runs.csv")

    if oracle_file is not None:
        oracle = independent_oracle(oracle_file, queries)
        for row in queries:
            expected = oracle[row["qid"]]
            actual = {
                "count": int(row["count"]), "hash": row["hash"],
                "first_ts": int(row["first_ts"]),
                "last_ts": int(row["last_ts"]),
            }
            wanted = {key: expected[key] for key in actual}
            checks.check(actual == wanted,
                         f"independent oracle mismatch for {row['qid']}: "
                         f"{actual} != {wanted}")


def compare_snapshot(snapshot: Path, current: Path, checks: Checks) -> None:
    old_queries = read_csv(snapshot / "queries.csv")
    new_queries = read_csv(current / "queries.csv")
    old_meta = json.loads((snapshot / "metadata.json").read_text(encoding="utf-8"))
    new_meta = json.loads((current / "metadata.json").read_text(encoding="utf-8"))
    checks.check(old_meta["file"]["sha256_before"] ==
                 new_meta["file"]["sha256_before"],
                 "regenerated input SHA-256 differs from the saved snapshot")
    for old, new in zip(old_queries, new_queries, strict=True):
        for field in ("qid", "signal", "start_ns", "end_ns", "count", "hash",
                      "first_ts", "last_ts", "modes_match"):
            checks.check(old[field] == new[field],
                         f"snapshot differs for {old['qid']}:{field}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--raw", required=True, type=Path)
    parser.add_argument("--file", type=Path)
    parser.add_argument("--snapshot", type=Path)
    args = parser.parse_args()
    checks = Checks()
    validate_raw(args.raw, args.file, checks)
    if args.snapshot:
        validate_raw(args.snapshot, None, checks)
        compare_snapshot(args.snapshot, args.raw, checks)
    if checks.failures:
        for failure in checks.failures[:30]:
            print(f"FAIL {failure}", file=sys.stderr)
        print(f"CHECKS pass={checks.passed} fail={len(checks.failures)}")
        return 1
    print(f"CHECKS pass={checks.passed} fail=0")
    print("VERIFY ALL-OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
