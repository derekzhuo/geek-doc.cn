#!/usr/bin/env python3
"""Validate per-round benchmark CSV and compute dispersion without third-party packages."""

import argparse
import csv
from pathlib import Path
import re
import statistics


def load(raw_dir: Path):
    groups = {}
    block_rows = []
    pattern = re.compile(
        r"^(single|multi|lto-single|lto-multi)-(macro|void|template)-(\d+)\.csv$"
    )

    for path in sorted(raw_dir.glob("*.csv")):
        match = pattern.match(path.name)
        if not match:
            raise RuntimeError(f"unexpected CSV name: {path.name}")
        scenario, impl, block = match.groups()
        with path.open(newline="") as handle:
            rows = list(csv.DictReader(handle))
        if len(rows) != 7:
            raise RuntimeError(f"{path}: expected 7 rounds, got {len(rows)}")
        if len({r["checksum"] for r in rows}) != 1:
            raise RuntimeError(f"{path}: inconsistent checksum")
        if len({r["depth"] for r in rows}) != 1:
            raise RuntimeError(f"{path}: inconsistent depth")
        if len({r["operations"] for r in rows}) != 1:
            raise RuntimeError(f"{path}: inconsistent operation count")

        key = (scenario, impl)
        groups.setdefault(key, []).extend(float(r["ns_per_op"]) for r in rows)
        block_rows.append({
            "scenario": scenario,
            "impl": impl,
            "block": int(block),
            "rounds": len(rows),
            "median_ns_per_op": statistics.median(float(r["ns_per_op"]) for r in rows),
            "checksum": rows[0]["checksum"],
            "depth": rows[0]["depth"],
        })

    for (scenario, impl), values in groups.items():
        if len(values) != 21:
            raise RuntimeError(f"{scenario}/{impl}: expected 21 samples, got {len(values)}")
    return groups, block_rows


def summarize(groups):
    medians = {key: statistics.median(values) for key, values in groups.items()}
    rows = []
    for (scenario, impl), values in sorted(groups.items()):
        mean = statistics.mean(values)
        stdev = statistics.stdev(values)
        median = statistics.median(values)
        rows.append({
            "scenario": scenario,
            "type_count": 1 if scenario.endswith("single") else 3,
            "impl": impl,
            "rounds": len(values),
            "min_ns_per_op": min(values),
            "median_ns_per_op": median,
            "max_ns_per_op": max(values),
            "mean_ns_per_op": mean,
            "stdev_ns_per_op": stdev,
            "cv_percent": stdev / mean * 100.0,
            "ratio_to_macro_median": median / medians[(scenario, "macro")],
        })
    return rows


def write_csv(path: Path, rows):
    with path.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("raw_dir", type=Path)
    parser.add_argument("--results-dir", type=Path, required=True)
    args = parser.parse_args()

    groups, block_rows = load(args.raw_dir)
    summary = summarize(groups)
    args.results_dir.mkdir(parents=True, exist_ok=True)
    write_csv(args.results_dir / "summary.csv", summary)
    write_csv(args.results_dir / "block-summary.csv", block_rows)

    block_medians = {
        (row["scenario"], row["impl"], row["block"]): row["median_ns_per_op"]
        for row in block_rows
    }
    paired_rows = []
    scenarios = sorted({row["scenario"] for row in block_rows})
    for scenario in scenarios:
        for impl in ("macro", "void", "template"):
            if impl == "macro":
                continue
            ratios = []
            for block in (1, 2, 3):
                macro_median = block_medians[(scenario, "macro", block)]
                impl_median = block_medians[(scenario, impl, block)]
                ratio = impl_median / macro_median
                ratios.append(ratio)
                paired_rows.append({
                    "scenario": scenario,
                    "impl": impl,
                    "block": block,
                    "macro_block_median_ns_per_op": macro_median,
                    "impl_block_median_ns_per_op": impl_median,
                    "ratio": ratio,
                })
            print(
                f"PAIRED scenario={scenario} impl={impl} blocks=3 "
                f"median_ratio={statistics.median(ratios):.3f} "
                f"min_ratio={min(ratios):.3f} max_ratio={max(ratios):.3f}"
            )
    write_csv(args.results_dir / "paired-ratios.csv", paired_rows)

    for row in summary:
        print(
            f"RESULT scenario={row['scenario']} impl={row['impl']} "
            f"rounds={row['rounds']} min={row['min_ns_per_op']:.3f} "
            f"median={row['median_ns_per_op']:.3f} "
            f"max={row['max_ns_per_op']:.3f} "
            f"cv_percent={row['cv_percent']:.3f} "
            f"ratio_to_macro={row['ratio_to_macro_median']:.3f}"
        )


if __name__ == "__main__":
    main()
