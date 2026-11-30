#!/usr/bin/env python3
"""Create two deliberate accounting errors without changing the source data."""

import csv
import sys
from pathlib import Path


def main():
    results = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    with (results / "gray.csv").open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        fields = reader.fieldnames
        rows = list(reader)
    assert rows[0]["step"] == "0" and rows[0]["hamming"] == "1"
    rows[0]["hamming"] = "0"
    with (results / "gray_stats_fault.csv").open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)

    with (results / "summary.csv").open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        fields = reader.fieldnames
        summary = list(reader)
    gray = next(row for row in summary if row["encoding"] == "gray")
    assert gray["total_hamming"] == "54"
    gray["total_hamming"] = "53"
    with (results / "summary_stats_fault.csv").open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        writer.writerows(summary)
    print("MUTATION_READY raw_step0_hamming=1_to_0 summary_gray_total=54_to_53")


if __name__ == "__main__":
    main()
