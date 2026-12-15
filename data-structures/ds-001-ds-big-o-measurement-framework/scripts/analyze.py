#!/usr/bin/env python3
"""Summarize raw rounds, fit four growth models, and plot measured values."""

import argparse
import csv
import math
from collections import defaultdict
from pathlib import Path

import matplotlib.pyplot as plt

CASE_ORDER = ("constant", "binary", "linear", "quadratic")
MODEL = {
    "constant": ("constant", "1"),
    "binary": ("log2_n", "log2(n)"),
    "linear": ("n", "n"),
    "quadratic": ("pairs", "n(n-1)/2"),
}
UNITS = {
    "constant": ("ns/access", 1.0),
    "binary": ("ns/search", 1.0),
    "linear": ("us/scan", 1000.0),
    "quadratic": ("ms/pass", 1_000_000.0),
}


def read_rows(path):
    groups = defaultdict(list)
    with path.open(newline="", encoding="utf-8") as handle:
        for row in csv.DictReader(handle):
            for key in ("n", "round", "repetitions", "timed_operations",
                        "work_per_operation", "elapsed_ns"):
                row[key] = int(row[key])
            row["ns_per_operation"] = float(row["ns_per_operation"])
            groups[(row["case"], row["n"])].append(row)
    return groups


def summarise(groups):
    summary = []
    for (case, n), rows in groups.items():
        rows.sort(key=lambda row: row["round"])
        values = sorted(row["ns_per_operation"] for row in rows)
        count = len(values)
        if count < 5:
            raise ValueError(f"{case} n={n} has only {count} rounds")
        if count % 2:
            median = values[count // 2]
        else:
            median = (values[count // 2 - 1] + values[count // 2]) / 2
        repetitions = {row["repetitions"] for row in rows}
        if len(repetitions) != 1:
            raise ValueError(f"{case} n={n} changed repetitions between rounds")
        checksums = {row["checksum"] for row in rows}
        if len(checksums) != 1:
            raise ValueError(f"{case} n={n} checksum changed between rounds")
        summary.append({
            "case": case,
            "n": n,
            "rounds": count,
            "repetitions": repetitions.pop(),
            "min_ns_per_operation": values[0],
            "median_ns_per_operation": median,
            "max_ns_per_operation": values[-1],
            "work_per_operation": rows[0]["work_per_operation"],
        })
    summary.sort(key=lambda row: (CASE_ORDER.index(row["case"]), row["n"]))
    return summary


def transformed_x(case, n):
    if case == "constant":
        return 1.0
    if case == "binary":
        return math.log2(n)
    if case == "linear":
        return float(n)
    return float(n * (n - 1) // 2)


def ols(xs, ys, constant=False):
    if constant:
        intercept = sum(ys) / len(ys)
        slope = 0.0
    else:
        mean_x = sum(xs) / len(xs)
        mean_y = sum(ys) / len(ys)
        sxx = sum((x - mean_x) ** 2 for x in xs)
        if sxx == 0:
            raise ValueError("cannot fit slope with zero x variance")
        slope = sum((x - mean_x) * (y - mean_y) for x, y in zip(xs, ys)) / sxx
        intercept = mean_y - slope * mean_x
    predictions = [intercept + slope * x for x in xs]
    sse = sum((y - prediction) ** 2 for y, prediction in zip(ys, predictions))
    mean_y = sum(ys) / len(ys)
    sst = sum((y - mean_y) ** 2 for y in ys)
    r2 = 1.0 - sse / sst if sst else float("nan")
    rmse = math.sqrt(sse / len(ys))
    return intercept, slope, r2, rmse


def fit_rows(summary):
    output = []
    for case in CASE_ORDER:
        points = [row for row in summary if row["case"] == case]
        ranges = [("all", points), ("upper_half", points[len(points) // 2:])]
        for range_name, selected in ranges:
            xs = [transformed_x(case, row["n"]) for row in selected]
            ys = [row["median_ns_per_operation"] for row in selected]
            intercept, slope, r2, rmse = ols(xs, ys, case == "constant")
            x_name, equation = MODEL[case]
            output.append({
                "case": case,
                "fit_range": range_name,
                "points": len(selected),
                "n_min": selected[0]["n"],
                "n_max": selected[-1]["n"],
                "x_transform": x_name,
                "model": equation,
                "intercept_ns": intercept,
                "slope_ns_per_x": slope,
                "r2": r2,
                "rmse_ns": rmse,
            })
    return output


def write_csv(path, rows, fieldnames):
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)


def plot(summary, fits, output):
    plt.rcParams["font.sans-serif"] = [
        "PingFang SC", "Hiragino Sans GB", "Noto Sans CJK SC", "sans-serif"
    ]
    plt.rcParams["axes.unicode_minus"] = False
    fig, axes = plt.subplots(2, 2, figsize=(10, 7.4))
    titles = {
        "constant": "O(1) 数组访问：缓存规模改变常数",
        "binary": "O(log n) 二分查找：斜率与缓存共同变化",
        "linear": "O(n) 线性扫描：每趟耗时近似随 n 增长",
        "quadratic": "O(n²) 嵌套工作：按无序整数对计量",
    }

    for ax, case in zip(axes.flat, CASE_ORDER):
        points = [row for row in summary if row["case"] == case]
        ns = [row["n"] for row in points]
        unit, divisor = UNITS[case]
        medians = [row["median_ns_per_operation"] / divisor for row in points]
        lower = [(row["median_ns_per_operation"] - row["min_ns_per_operation"]) / divisor
                 for row in points]
        upper = [(row["max_ns_per_operation"] - row["median_ns_per_operation"]) / divisor
                 for row in points]
        ax.errorbar(ns, medians, yerr=[lower, upper], fmt="o-", markersize=3.8,
                    linewidth=1.5, color="#2C7BE5", ecolor="#9BBBE8",
                    capsize=2.5, label="5 轮中位数及最小—最大范围")

        fit = next(row for row in fits
                   if row["case"] == case and row["fit_range"] == "all")
        predictions = []
        for n in ns:
            x = transformed_x(case, n)
            predictions.append((fit["intercept_ns"] + fit["slope_ns_per_x"] * x) / divisor)
        ax.plot(ns, predictions, "--", color="#E08A1E", linewidth=1.3,
                label="全范围最小二乘拟合")
        ax.set_title(f"{titles[case]}\n$R^2$={fit['r2']:.6f}（仅描述拟合）", fontsize=10.5)
        ax.set_ylabel(unit)
        ax.grid(True, alpha=0.22)

        if case in ("constant", "binary"):
            ax.set_xscale("log", base=2)
            ticks = [1024, 65536, 1048576, 8388608]
            ax.set_xticks(ticks)
            ax.set_xticklabels(["1K", "64K", "1M", "8M"])
        elif case == "linear":
            ax.set_xticks([0, 2097152, 4194304, 6291456, 8388608])
            ax.set_xticklabels(["0", "2M", "4M", "6M", "8M"])
            ax.set_xlabel("n（元素数）")
        else:
            ax.set_xticks([128, 1024, 2048, 3072, 4096])
            ax.set_xticklabels(["128", "1K", "2K", "3K", "4K"])
            ax.set_xlabel("n（元素数）")

    handles, labels = axes.flat[0].get_legend_handles_labels()
    fig.legend(handles, labels, loc="upper center", ncol=2, frameon=False,
               bbox_to_anchor=(0.5, 0.965), fontsize=9)
    fig.suptitle("四种工作负载的实测增长（同一容器、-O2、固定输入）", fontsize=13, y=0.995)
    fig.tight_layout(rect=(0, 0, 1, 0.92))
    output.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(output, bbox_inches="tight")
    plt.close(fig)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("csv", type=Path)
    parser.add_argument("--results-dir", type=Path, default=Path("results"))
    parser.add_argument("--plot", type=Path, default=Path("results/growth.svg"))
    args = parser.parse_args()

    summary = summarise(read_rows(args.csv))
    fits = fit_rows(summary)
    args.results_dir.mkdir(parents=True, exist_ok=True)
    write_csv(args.results_dir / "summary.csv", summary, list(summary[0]))
    write_csv(args.results_dir / "fits.csv", fits, list(fits[0]))

    for row in fits:
        print("FIT case={case} range={fit_range} points={points} "
              "n={n_min}..{n_max} intercept_ns={intercept_ns:.6f} "
              "slope_ns_per_x={slope_ns_per_x:.9f} r2={r2:.6f} "
              "rmse_ns={rmse_ns:.3f}".format(**row))
    for row in summary:
        if row["n"] in (1024, 2048, 1048576, 8388608) or row["n"] in (128, 4096):
            print("MEDIAN case={case} n={n} rounds={rounds} "
                  "min_ns={min_ns_per_operation:.3f} "
                  "median_ns={median_ns_per_operation:.3f} "
                  "max_ns={max_ns_per_operation:.3f}".format(**row))
    plot(summary, fits, args.plot)
    print(f"SUMMARY_CSV={args.results_dir / 'summary.csv'}")
    print(f"FITS_CSV={args.results_dir / 'fits.csv'}")
    print(f"PLOT={args.plot}")


if __name__ == "__main__":
    main()
