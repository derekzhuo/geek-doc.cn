#!/usr/bin/env python3
"""独立检查 CSV 行数、哈希、汇总中位数和阴性对照。"""

import argparse
import csv
import json
import statistics
from collections import defaultdict
from pathlib import Path


def read_csv(path: Path) -> list[dict]:
    with path.open(encoding="utf-8", newline="") as handle:
        return list(csv.DictReader(handle))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--rounds", type=int, default=5)
    parser.add_argument("--recompress-rounds", type=int, default=3)
    args = parser.parse_args()

    checks = 0

    def check(condition: bool, message: str) -> None:
        nonlocal checks
        checks += 1
        if not condition:
            raise AssertionError(message)

    manifest = json.loads((args.out / "raw-manifest.json").read_text(encoding="utf-8"))
    expected_inputs = {row["group"]: row for row in manifest["samples"]}
    runs = read_csv(args.out / "runs.csv")
    summaries = read_csv(args.out / "summary.csv")
    negatives = read_csv(args.out / "negative-controls.csv")
    precompressed = json.loads((args.out / "precompressed.json").read_text(encoding="utf-8"))

    primary = [row for row in runs if row["scope"] == "primary"]
    recompress = [row for row in runs if row["scope"] == "recompress"]
    check(len(primary) == 3 * 6 * args.rounds, f"primary row count {len(primary)}")
    check(len(recompress) == 2 * 2 * args.recompress_rounds, f"recompress row count {len(recompress)}")

    grouped = defaultdict(list)
    for row in runs:
        key = (row["scope"], row["group"], row["tool"], row["level"])
        grouped[key].append(row)
        check(row["integrity"] == "ok", f"integrity {key} round {row['round']}")
        check(row["decompressed_sha256"] == row["source_sha256"], f"hash {key}")
        check(int(row["archive_bytes"]) > 0, f"archive size {key}")
        for phase in ("compress", "decompress"):
            wall = float(row[f"{phase}_wall_ms"])
            cpu = float(row[f"{phase}_cpu_ms"])
            check(wall >= 0 and cpu >= 0, f"timing {key} {phase}")

    for group, expected in expected_inputs.items():
        for row in primary:
            if row["group"] == group:
                check(int(row["source_bytes"]) == expected["bytes"], f"source bytes {group}")
                check(row["source_sha256"] == expected["sha256"], f"source hash {group}")

    for entry in precompressed:
        for row in recompress:
            if row["group"] == entry["group"]:
                check(int(row["source_bytes"]) == entry["bytes"], f"inner bytes {entry['group']}")
                check(row["source_sha256"] == entry["sha256"], f"inner hash {entry['group']}")
                check(row["original_group"] == "irregular-text", "inner provenance")

    expected_summary_keys = set(grouped)
    actual_summary_keys = {
        (row["scope"], row["group"], row["tool"], row["level"]) for row in summaries
    }
    check(actual_summary_keys == expected_summary_keys, "summary key coverage")

    for summary in summaries:
        key = (summary["scope"], summary["group"], summary["tool"], summary["level"])
        items = grouped[key]
        expected_rounds = args.rounds if summary["scope"] == "primary" else args.recompress_rounds
        check(len(items) == expected_rounds, f"round count {key}")
        check(int(summary["rounds"]) == expected_rounds, f"summary rounds {key}")
        archive_values = [int(row["archive_bytes"]) for row in items]
        check(float(summary["archive_bytes"]) == statistics.median(archive_values), f"archive median {key}")
        check(summary["archive_sha256_stable"] == "True", f"archive deterministic {key}")
        for phase in ("compress", "decompress"):
            values = [float(row[f"{phase}_cpu_ms"]) for row in items]
            check(
                abs(float(summary[f"{phase}_cpu_ms_median"]) - statistics.median(values)) < 0.001,
                f"{phase} CPU median {key}",
            )

    check(len(negatives) == 2, "negative control count")
    inner_by_group = {entry["group"]: entry for entry in precompressed}
    for row in negatives:
        inner = inner_by_group[row["source_group"]]
        original = expected_inputs[inner["original_group"]]
        check(row["rejected"] == "yes", f"truncated accepted: {row['tool']}")
        check(int(row["test_rc"]) != 0, f"test rc: {row['tool']}")
        check(int(row["decompress_rc"]) != 0, f"decompress rc: {row['tool']}")
        check(row["expected_sha256"] == inner["sha256"], f"inner archive hash: {row['tool']}")
        check(row["output_sha256"] != original["sha256"], f"partial output equals source: {row['tool']}")
        check(int(row["output_bytes"]) < original["bytes"], f"partial output size: {row['tool']}")

    env = json.loads((args.out / "environment.json").read_text(encoding="utf-8"))
    check("gzip" in env["compression"] and "zstd" in env["compression"], "tool versions")

    print(
        f"VERIFY inputs={len(expected_inputs)} primary_rows={len(primary)} "
        f"recompress_rows={len(recompress)} summary_rows={len(summaries)} "
        f"negative_controls={len(negatives)}"
    )
    print(f"VERIFY checks={checks} fail=0")
    selected = {
        ("repetitive-text", "gzip", "6"),
        ("repetitive-text", "zstd", "3"),
        ("repetitive-text", "zstd", "19"),
        ("irregular-text", "gzip", "6"),
        ("irregular-text", "zstd", "19"),
        ("binary-trace", "gzip", "6"),
        ("binary-trace", "zstd", "3"),
        ("binary-trace", "zstd", "19"),
    }
    print("KEY group tool level archive_bytes savings_pct compress_cpu_ms decompress_cpu_ms delta_bytes")
    for row in summaries:
        key = (row["group"], row["tool"], row["level"])
        if row["scope"] == "recompress" or key in selected:
            delta = int(float(row["archive_bytes"])) - int(row["source_bytes"])
            print(
                f"KEY {row['group']} {row['tool']}-{row['level']} "
                f"{float(row['archive_bytes']):.0f} {float(row['savings_median_pct']):.2f} "
                f"{float(row['compress_cpu_ms_median']):.1f} "
                f"{float(row['decompress_cpu_ms_median']):.1f} {delta:+d}"
            )
    print("VERIFY ALL-OK sha256-roundtrips=ok truncated-streams=rejected summary=consistent")


if __name__ == "__main__":
    main()
