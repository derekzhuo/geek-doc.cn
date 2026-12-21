#!/usr/bin/env python3
"""Summarize per-round timings and optionally draw the measured runtime figure."""

import argparse
import csv
import json
import statistics
from collections import defaultdict
from pathlib import Path

ORDER = ("uniform", "sorted", "reverse", "duplicate", "skew")
PHASES = ("sort", "hash_build", "hash_query", "hash_total")


def read_rounds(path):
    with path.open(newline="", encoding="utf-8") as f:
        rows = list(csv.DictReader(f))
    for row in rows:
        row["round"] = int(row["round"])
        row["elapsed_ns"] = int(row["elapsed_ns"])
        row["map_size"] = int(row["map_size"])
        row["bucket_count"] = int(row["bucket_count"])
        row["max_bucket_size"] = int(row["max_bucket_size"])
        row["query_count"] = int(row["query_count"])
    return rows


def describe(values):
    median = statistics.median(values)
    mad = statistics.median(abs(value - median) for value in values)
    return {
        "rounds": len(values),
        "median_ns": median,
        "mad_ns": mad,
        "mad_over_median": mad / median if median else None,
        "min_ns": min(values),
        "max_ns": max(values),
        "range_over_median": (max(values) - min(values)) / median if median else None,
    }


def summarize(rows, manifest):
    grouped = defaultdict(list)
    metadata = {}
    for row in rows:
        key = (row["distribution"], row["phase"])
        grouped[key].append((row["round"], row["elapsed_ns"]))
        metadata[key] = row

    by_round = defaultdict(dict)
    for row in rows:
        if row["phase"] in ("hash_build", "hash_query"):
            by_round[(row["distribution"], row["round"])][row["phase"]] = row["elapsed_ns"]
    for (dist, round_number), phases in by_round.items():
        grouped[(dist, "hash_total")].append(
            (round_number, phases["hash_build"] + phases["hash_query"])
        )

    result = {"inputs": manifest["distributions"], "query_positions": manifest["query_positions"],
              "timing": {}}
    for dist in ORDER:
        result["timing"][dist] = {}
        for phase in PHASES:
            values = [value for _, value in sorted(grouped[(dist, phase)])]
            stats = describe(values)
            meta = metadata.get((dist, phase)) or metadata.get((dist, "hash_build"))
            if phase in ("sort", "hash_build"):
                denominator = manifest["n"]
                unit = "element"
            elif phase == "hash_query":
                denominator = manifest["query_positions"]["count"]
                unit = "hit"
            else:
                denominator = 1
                unit = "whole build+query round"
            stats["denominator"] = denominator
            stats["unit"] = unit
            stats["median_ns_per_op"] = stats["median_ns"] / denominator
            stats["min_ns_per_op"] = stats["min_ns"] / denominator
            stats["max_ns_per_op"] = stats["max_ns"] / denominator
            stats["map_size"] = meta["map_size"] if phase != "sort" else 0
            stats["bucket_count"] = meta["bucket_count"] if phase != "sort" else 0
            stats["max_bucket_size"] = meta["max_bucket_size"] if phase != "sort" else 0
            result["timing"][dist][phase] = stats

    for phase in PHASES:
        baseline = result["timing"]["uniform"][phase]["median_ns"]
        for dist in ORDER:
            result["timing"][dist][phase]["ratio_to_uniform"] = (
                result["timing"][dist][phase]["median_ns"] / baseline
            )
    return result


def write_csv(summary, path):
    fields = ["distribution", "phase", "rounds", "median_ns", "mad_ns",
              "mad_over_median", "min_ns", "max_ns", "range_over_median",
              "denominator", "unit", "median_ns_per_op", "min_ns_per_op",
              "max_ns_per_op", "ratio_to_uniform", "map_size", "bucket_count",
              "max_bucket_size"]
    with path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=fields)
        writer.writeheader()
        for dist in ORDER:
            for phase in PHASES:
                row = {"distribution": dist, "phase": phase}
                row.update(summary["timing"][dist][phase])
                writer.writerow({key: row[key] for key in fields})


def write_input_csv(manifest, path):
    fields = ["distribution", "n", "distinct_keys", "singleton_keys", "max_frequency",
              "top1_share", "top10_share", "entropy_bits",
              "nondecreasing_adjacent_share", "nonincreasing_adjacent_share", "sha256"]
    with path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=fields, extrasaction="ignore")
        writer.writeheader()
        for dist in ORDER:
            writer.writerow({"distribution": dist, **manifest["distributions"][dist]})


def write_markdown(summary, path):
    lines = ["# 输入分布与计时汇总", "", "## 实际输入统计", "",
             "| 输入 | 不同键 | 最高频占比 | 前 10 键占比 | 熵（bit） | 非降相邻 | 非升相邻 |",
             "|---|---:|---:|---:|---:|---:|---:|"]
    for dist in ORDER:
        item = summary["inputs"][dist]
        lines.append(
            f"| {dist} | {item['distinct_keys']} | {item['top1_share']:.4%} | "
            f"{item['top10_share']:.4%} | {item['entropy_bits']:.4f} | "
            f"{item['nondecreasing_adjacent_share']:.4%} | "
            f"{item['nonincreasing_adjacent_share']:.4%} |"
        )
    lines.extend(["", "## 7 轮计时", "",
                  "| 输入 | 排序中位 ms | 范围 ms | 哈希构建中位 ms | 范围 ms | 查询中位 ns/次 | 范围 ns/次 |",
                  "|---|---:|---:|---:|---:|---:|---:|"])
    for dist in ORDER:
        sort = summary["timing"][dist]["sort"]
        build = summary["timing"][dist]["hash_build"]
        query = summary["timing"][dist]["hash_query"]
        lines.append(
            f"| {dist} | {sort['median_ns'] / 1e6:.3f} | "
            f"{sort['min_ns'] / 1e6:.3f}–{sort['max_ns'] / 1e6:.3f} | "
            f"{build['median_ns'] / 1e6:.3f} | "
            f"{build['min_ns'] / 1e6:.3f}–{build['max_ns'] / 1e6:.3f} | "
            f"{query['median_ns_per_op']:.2f} | "
            f"{query['min_ns_per_op']:.2f}–{query['max_ns_per_op']:.2f} |"
        )
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def plot(summary, path):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    plt.rcParams["font.sans-serif"] = ["PingFang SC", "Arial Unicode MS", "Noto Sans CJK SC", "DejaVu Sans"]
    plt.rcParams["axes.unicode_minus"] = False
    labels = ["均匀\nuniform", "已排序\nsorted", "逆序\nreverse", "高重复\nduplicate", "偏态\nskew"]
    panels = [
        ("sort", "std::sort", "总耗时（ms）", 1e6, 1.0),
        ("hash_build", "unordered_map 构建", "总耗时（ms）", 1e6, 1.0),
        ("hash_query", "200,000 次命中查询", "每次查询（ns）", 1.0,
         summary["query_positions"]["count"]),
    ]
    fig, axes = plt.subplots(1, 3, figsize=(13.2, 4.8))
    x = list(range(len(ORDER)))
    for ax, (phase, title, ylabel, divisor, denominator) in zip(axes, panels):
        medians, lows, highs = [], [], []
        for dist in ORDER:
            item = summary["timing"][dist][phase]
            scale = divisor * denominator
            med = item["median_ns"] / scale
            medians.append(med)
            lows.append(med - item["min_ns"] / scale)
            highs.append(item["max_ns"] / scale - med)
        ax.errorbar(x, medians, yerr=[lows, highs], fmt="o", markersize=6,
                    color="#2C7BE5", ecolor="#7B8AA5", elinewidth=1.3,
                    capsize=4, capthick=1.2)
        ax.set_xticks(x, labels, fontsize=9)
        ax.set_title(title, fontsize=12)
        ax.set_ylabel(ylabel)
        ax.grid(axis="y", alpha=0.22)
        ax.set_axisbelow(True)
        for index, value in enumerate(medians):
            ax.annotate(f"{value:.2f}" if phase == "hash_query" else f"{value:.1f}",
                        (index, value), textcoords="offset points", xytext=(0, 9),
                        ha="center", fontsize=8.5, color="#33415C")
        ax.margins(y=0.22)
    n = summary["inputs"]["uniform"]["n"]
    fig.suptitle(f"五类输入的实际耗时对照（n={n:,}，7 轮中位数与最小–最大范围）", fontsize=14)
    fig.text(0.5, 0.015,
             "排序与构建处理 1,000,000 个 32 位键；查询使用同一组位置且全部命中。误差线不表示置信区间。",
             ha="center", fontsize=9, color="#5B6B8C")
    fig.tight_layout(rect=(0, 0.055, 1, 0.93))
    path.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(path, format="svg", bbox_inches="tight")
    plt.close(fig)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("rounds_csv", type=Path)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--results-dir", type=Path, required=True)
    parser.add_argument("--plot", type=Path)
    args = parser.parse_args()

    manifest = json.loads(args.manifest.read_text(encoding="utf-8"))
    rows = read_rounds(args.rounds_csv)
    summary = summarize(rows, manifest)
    args.results_dir.mkdir(parents=True, exist_ok=True)
    (args.results_dir / "summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    write_csv(summary, args.results_dir / "summary.csv")
    write_input_csv(manifest, args.results_dir / "input-stats.csv")
    write_markdown(summary, args.results_dir / "summary.md")

    for dist in ORDER:
        sort = summary["timing"][dist]["sort"]
        build = summary["timing"][dist]["hash_build"]
        query = summary["timing"][dist]["hash_query"]
        print(
            f"SUMMARY {dist} sort_med_ms={sort['median_ns'] / 1e6:.3f} "
            f"range={sort['min_ns'] / 1e6:.3f}-{sort['max_ns'] / 1e6:.3f} "
            f"build_med_ms={build['median_ns'] / 1e6:.3f} "
            f"query_med_ns={query['median_ns_per_op']:.3f} "
            f"query_range={query['min_ns_per_op']:.3f}-{query['max_ns_per_op']:.3f} "
            f"map_size={build['map_size']} "
            f"max_bucket_size={build['max_bucket_size']}"
        )
    if args.plot:
        plot(summary, args.plot)
        print(f"PLOT {args.plot}")


if __name__ == "__main__":
    main()
