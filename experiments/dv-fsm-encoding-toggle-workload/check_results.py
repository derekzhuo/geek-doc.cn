#!/usr/bin/env python3
"""Independently replay the weighted trace and verify RTL Hamming records."""

import argparse
import csv
import sys
from collections import Counter
from pathlib import Path

NAMES = ["IDLE", "FETCH", "DECODE", "EXECUTE", "WRITE", "WAIT"]
GROUPS = [
    (0, 1, 0, 6),
    (1, 2, 0, 9),
    (2, 3, 0, 7),
    (2, 5, 1, 2),
    (3, 4, 0, 7),
    (4, 1, 0, 3),
    (4, 0, 1, 4),
    (5, 0, 0, 2),
]
CODES = {
    "binary": ["000000", "000001", "000010", "000011", "000100", "000101"],
    "gray": ["000000", "000001", "000011", "000010", "000110", "000100"],
    "onehot": ["000001", "000010", "000100", "001000", "010000", "100000"],
}
TOTALS = {"binary": 72, "gray": 54, "onehot": 80}
FIELDS = ["step", "from_id", "to_id", "request", "from_code", "to_code", "hamming"]


def trace():
    result = []

    def add(source, target, request, count=1):
        result.extend((source, target, request) for _ in range(count))

    add(0, 1, 0); add(1, 2, 0); add(2, 3, 0); add(3, 4, 0); add(4, 1, 0)
    for _ in range(2):
        add(1, 2, 0); add(2, 3, 0); add(3, 4, 0); add(4, 1, 0)
    add(1, 2, 0); add(2, 3, 0); add(3, 4, 0); add(4, 0, 1)
    for _ in range(3):
        add(0, 1, 0); add(1, 2, 0); add(2, 3, 0); add(3, 4, 0); add(4, 0, 1)
    for _ in range(2):
        add(0, 1, 0); add(1, 2, 0); add(2, 5, 1); add(5, 0, 0)
    return result


def hamming(a, b):
    return sum(x != y for x, y in zip(a, b))


def load_rows(path):
    with path.open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        if reader.fieldnames != FIELDS:
            raise ValueError(f"bad header: {reader.fieldnames}")
        return list(reader)


def compare_rows(rows, encoding):
    errors = []
    expected_trace = trace()
    if len(rows) != len(expected_trace):
        errors.append(("length", len(expected_trace), len(rows)))
        return errors, 0
    total = 0
    for index, (row, (source, target, request)) in enumerate(zip(rows, expected_trace)):
        expected = {
            "step": str(index),
            "from_id": str(source),
            "to_id": str(target),
            "request": str(request),
            "from_code": CODES[encoding][source],
            "to_code": CODES[encoding][target],
        }
        expected["hamming"] = str(hamming(expected["from_code"], expected["to_code"]))
        for field in FIELDS:
            if row[field] != expected[field]:
                errors.append((index, field, expected[field], row[field]))
        try:
            total += int(row["hamming"])
        except ValueError:
            pass
    return errors, total


def write_summary(results):
    with (results / "summary.csv").open("w", newline="", encoding="utf-8") as handle:
        writer = csv.writer(handle)
        writer.writerow(["encoding", "transitions", "total_hamming", "max_hamming"])
        for encoding in ("binary", "gray", "onehot"):
            rows = load_rows(results / f"{encoding}.csv")
            values = [int(row["hamming"]) for row in rows]
            writer.writerow([encoding, len(values), sum(values), max(values)])


def check_normal(results):
    failed = False
    for encoding in ("binary", "gray", "onehot"):
        errors, total = compare_rows(load_rows(results / f"{encoding}.csv"), encoding)
        if errors or total != TOTALS[encoding]:
            print(f"CHECK_FAIL encoding={encoding} errors={len(errors)} total={total}")
            failed = True
        else:
            print(f"CHECK_PASS encoding={encoding} transitions=40 total_hamming={total}")
    if failed:
        return 2
    write_summary(results)
    print("SUMMARY_WRITTEN rows=3 source=independent_replay")
    return 0


def check_encoding_fault(results):
    rows = load_rows(results / "gray_fault.csv")
    errors, total = compare_rows(rows, "gray")
    affected_rows = {error[0] for error in errors if isinstance(error[0], int)}
    kinds = Counter()
    for index in affected_rows:
        source = int(rows[index]["from_id"])
        target = int(rows[index]["to_id"])
        kinds[f"{NAMES[source]}->{NAMES[target]}"] += 1
    expected_kinds = {"EXECUTE->WRITE": 7, "WRITE->FETCH": 3, "WRITE->IDLE": 4}
    if total == 62 and affected_rows and len(affected_rows) == 14 and kinds == expected_kinds:
        print("CHECK_FAIL kind=encoding rows=14 kinds=3 total=54_to_62")
        print("ENCODING_DETAIL EXECUTE_WRITE=7 WRITE_FETCH=3 WRITE_IDLE=4")
        return 1
    print(f"UNEXPECTED_ENCODING_SIGNATURE errors={len(errors)} rows={len(affected_rows)} total={total}")
    return 2


def check_statistics_fault(results):
    rows = load_rows(results / "gray_stats_fault.csv")
    errors, _ = compare_rows(rows, "gray")
    with (results / "summary_stats_fault.csv").open(newline="", encoding="utf-8") as handle:
        summary = list(csv.DictReader(handle))
    gray_summary = next((row for row in summary if row["encoding"] == "gray"), None)
    summary_total = gray_summary["total_hamming"] if gray_summary else "missing"
    raw_signature = len(errors) == 1 and errors[0] == (0, "hamming", "1", "0")
    if raw_signature and summary_total == "53":
        print("CHECK_FAIL kind=statistics errors=2 raw_step=0 hamming=1_to_0")
        print("STATISTICS_DETAIL summary_gray_total=54_to_53")
        return 1
    print(f"UNEXPECTED_STATISTICS_SIGNATURE errors={errors} summary_total={summary_total}")
    return 2


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("results", type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--encoding-fault", action="store_true")
    mode.add_argument("--statistics-fault", action="store_true")
    args = parser.parse_args()
    try:
        if args.encoding_fault:
            return check_encoding_fault(args.results)
        if args.statistics_fault:
            return check_statistics_fault(args.results)
        return check_normal(args.results)
    except (OSError, ValueError, KeyError) as error:
        print(f"CHECK_ERROR {error}")
        return 2


if __name__ == "__main__":
    sys.exit(main())
