#!/usr/bin/env python3
"""Summarize raw CSV from bench.c and optionally draw the four-trap figure."""

import argparse
import csv
import json
import statistics
from collections import defaultdict
from pathlib import Path


def read_csv(path):
    with path.open(newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def med(values):
    return statistics.median(values)


def summarize(raw: Path):
    out = {}

    opt = defaultdict(list)
    for row in read_csv(raw / "opt.csv"):
        opt[row["variant"]].append(int(row["elapsed_ns"]))
    out["opt"] = {}
    for name, values in opt.items():
        out["opt"][name] = {
            "rounds": len(values),
            "median_total_ns": med(values),
            "median_ns_per_iter": med(values) / 1_000_000,
            "min_total_ns": min(values),
            "max_total_ns": max(values),
        }
    out["opt"]["dead_vs_blackbox_ratio"] = (
        out["opt"]["blackbox"]["median_total_ns"]
        / out["opt"]["dead"]["median_total_ns"]
    )
    out["opt"]["volatile_over_blackbox"] = (
        out["opt"]["volatile"]["median_total_ns"]
        / out["opt"]["blackbox"]["median_total_ns"]
    )

    warm = read_csv(raw / "warmup.csv")
    warm_ns = [int(r["elapsed_ns"]) for r in warm]
    steady = warm_ns[1:]
    out["warmup"] = {
        "elements": int(warm[0]["elements"]),
        "rounds": len(warm),
        "first_ns": warm_ns[0],
        "first_ns_per_element": warm_ns[0] / int(warm[0]["elements"]),
        "first_minor_faults": int(warm[0]["minor_faults"]),
        "steady_median_ns": med(steady),
        "steady_ns_per_element": med(steady) / int(warm[0]["elements"]),
        "steady_min_ns": min(steady),
        "steady_max_ns": max(steady),
        "steady_max_over_median": max(steady) / med(steady),
        "first_over_steady": warm_ns[0] / med(steady),
        "steady_minor_faults_last": int(warm[-1]["minor_faults"]),
        "all_median_ns": med(warm_ns),
    }

    out["clock"] = {}
    for clock in ("highres", "coarse"):
        single = read_csv(raw / f"clock_single_{clock}.csv")
        deltas = [int(r["elapsed_ns"]) for r in single]
        ordered = sorted(deltas)
        batches = defaultdict(list)
        for row in read_csv(raw / f"clock_batch_{clock}.csv"):
            batches[int(row["batch_size"])].append(int(row["elapsed_ns"]))
        out["clock"][clock] = {
            "trials": len(deltas),
            "single_median_ns": med(deltas),
            "single_p95_ns": ordered[int((len(ordered) - 1) * 0.95)],
            "single_max_ns": max(deltas),
            "zero_reads": sum(1 for x in deltas if x == 0),
            "batch": {
                str(size): {
                    "rounds": len(values),
                    "median_total_ns": med(values),
                    "median_ns_per_op": med(values) / size,
                }
                for size, values in sorted(batches.items())
            },
        }
    out["clock"]["coarse_batch_error_vs_highres"] = {}
    for size in out["clock"]["highres"]["batch"]:
        high = out["clock"]["highres"]["batch"][size]["median_ns_per_op"]
        coarse = out["clock"]["coarse"]["batch"][size]["median_ns_per_op"]
        out["clock"]["coarse_batch_error_vs_highres"][size] = (coarse - high) / high

    noise = defaultdict(list)
    for row in read_csv(raw / "noise.csv"):
        noise[row["phase"]].append(int(row["elapsed_ns"]))
    out["noise"] = {}
    all_values = []
    for phase, values in noise.items():
        all_values.extend(values)
        out["noise"][phase] = {
            "rounds": len(values),
            "median_ns_per_element": med(values) / 4_000_000,
            "min_ns_per_element": min(values) / 4_000_000,
            "max_ns_per_element": max(values) / 4_000_000,
        }
    ordered = sorted(all_values)
    out["noise"]["all"] = {
        "rounds": len(all_values),
        "median_ns_per_element": med(all_values) / 4_000_000,
        "p95_ns_per_element": ordered[int((len(ordered) - 1) * 0.95)] / 4_000_000,
        "max_ns_per_element": max(all_values) / 4_000_000,
        "max_over_baseline_median": max(all_values)
        / med(noise.get("baseline", all_values)),
    }
    return out


def plot(summary, raw: Path, dest: Path):
    import matplotlib

    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    plt.rcParams["font.sans-serif"] = [
        "PingFang SC", "Hiragino Sans GB", "Noto Sans CJK SC", "sans-serif"
    ]
    plt.rcParams["axes.unicode_minus"] = False
    blue = "#2C7BE5"
    red = "#D9534F"
    orange = "#E08A1E"
    green = "#2E9E6B"
    gray = "#5B6B8C"

    fig, axes = plt.subplots(2, 2, figsize=(9, 7.4))
    fig.subplots_adjust(hspace=0.42, wspace=0.30)

    # A: compiler elimination
    ax = axes[0, 0]
    names = ["dead", "volatile", "blackbox"]
    labels = ["结果未使用", "volatile 逐次写", "返回值黑盒消费"]
    values = [summary["opt"][n]["median_ns_per_iter"] for n in names]
    bars = ax.bar(labels, values, color=[red, orange, blue], width=0.62)
    ax.set_yscale("log")
    ax.set_ylim(2e-5, 3)
    ax.set_ylabel("ns / 元素（对数轴）")
    ax.set_title("① 优化消除：同一求和循环的三种结果处理", fontsize=10.5)
    ax.grid(axis="y", alpha=0.25)
    for bar, value in zip(bars, values):
        ax.text(bar.get_x() + bar.get_width() / 2, value * 1.25,
                f"{value:.6f}" if value < 0.001 else f"{value:.3f}",
                ha="center", va="bottom", fontsize=8.5)
    ax.tick_params(axis="x", labelsize=8.5)

    # B: warmup rounds
    ax = axes[0, 1]
    warm = read_csv(raw / "warmup.csv")
    xs = [int(r["round"]) for r in warm]
    ys = [int(r["elapsed_ns"]) / int(r["elements"]) for r in warm]
    ax.plot(xs[1:], ys[1:], "-o", color=blue, markersize=3.5,
            linewidth=1.2, label="后续轮次")
    ax.plot(xs[0], ys[0], "o", color=red, markersize=7, label="第 0 轮")
    steady = summary["warmup"]["steady_ns_per_element"]
    ax.axhline(steady, color=green, linestyle="--", linewidth=1.2,
               label=f"稳定态中位 {steady:.3f}")
    ax.annotate(
        f"首轮 {ys[0]:.3f}\n缺页 {summary['warmup']['first_minor_faults']} 次",
        xy=(xs[0], ys[0]), xytext=(2.0, 0.755),
        fontsize=8.5, color=red,
        arrowprops={"arrowstyle": "->", "color": red, "lw": 0.9},
    )
    ax.set_xlabel("轮次")
    ax.set_ylabel("ns / 元素")
    ax.set_title("② 冷启动：64 MB 新映射首次遍历", fontsize=10.5)
    ax.grid(alpha=0.25)
    ax.legend(fontsize=7.8, loc="upper right")

    # C: clock granularity
    ax = axes[1, 0]
    sizes = [1000, 20000, 200000]
    high = [summary["clock"]["highres"]["batch"][str(s)]["median_ns_per_op"]
            for s in sizes]
    coarse = [summary["clock"]["coarse"]["batch"][str(s)]["median_ns_per_op"]
              for s in sizes]
    x = range(len(sizes))
    width = 0.36
    b1 = ax.bar([i - width / 2 for i in x], high, width,
                label="CLOCK_MONOTONIC", color=blue)
    b2 = ax.bar([i + width / 2 for i in x], coarse, width,
                label="MONOTONIC_COARSE", color=orange)
    ax.set_xticks(list(x), [str(s) for s in sizes])
    ax.set_xlabel("每次计时区间包含的 short_work 调用数")
    ax.set_ylabel("ns / 次")
    ax.set_ylim(0, 215)
    ax.set_title("③ 时钟粒度：批量越大，量化误差越小", fontsize=10.5)
    ax.grid(axis="y", alpha=0.25)
    ax.legend(fontsize=7.8, loc="upper left", framealpha=0.95)
    for bars in (b1, b2):
        for bar in bars:
            value = bar.get_height()
            ax.text(bar.get_x() + bar.get_width() / 2, value + 3,
                    f"{value:.1f}", ha="center", va="bottom", fontsize=8)

    # D: noise rounds
    ax = axes[1, 1]
    noise = read_csv(raw / "noise.csv")
    colors = {"baseline": blue, "neighbor": orange, "recovery": green,
              "unpinned": blue}
    start = 0
    for phase in ("baseline", "neighbor", "recovery", "unpinned"):
        rows = [r for r in noise if r["phase"] == phase]
        if not rows:
            continue
        ys = [int(r["elapsed_ns"]) / int(r["elements"]) for r in rows]
        xs = list(range(start, start + len(rows)))
        ax.plot(xs, ys, "o-", markersize=3, linewidth=1,
                color=colors[phase], label=phase)
        start += len(rows)
    baseline_med = summary["noise"].get("baseline", {}).get(
        "median_ns_per_element",
        summary["noise"]["all"]["median_ns_per_element"],
    )
    ax.axhline(baseline_med, color=gray, linestyle="--", linewidth=1)
    ax.set_yscale("log")
    ax.set_xlabel("同一负载的连续轮次")
    ax.set_ylabel("ns / 元素（对数轴）")
    ax.set_title("④ 共享环境：中位数稳定，尾部离群仍在", fontsize=10.5)
    ax.grid(alpha=0.25, which="both")
    ax.legend(fontsize=7.5, loc="upper right")
    noise_values = [int(r["elapsed_ns"]) / int(r["elements"]) for r in noise]
    max_v = max(noise_values)
    max_x = noise_values.index(max_v)
    ax.annotate(f"最大 {max_v:.2f}", xy=(max_x, max_v),
                xytext=(max(0, max_x - 8), max_v * 0.68), fontsize=8.3,
                color=red,
                arrowprops={"arrowstyle": "->", "color": red, "lw": 0.9})

    fig.text(0.5, 0.015,
             "数据：GCC 13.3.0 / C17 -O2，Linux x86_64 容器，2026-12-21；"
             "每点为实测轮次，未删除离群值。",
             ha="center", fontsize=8, color=gray)
    fig.savefig(dest, format="svg", bbox_inches="tight")
    plt.close(fig)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("raw", type=Path, nargs="?", default=Path("results/raw"))
    parser.add_argument("--json", type=Path, default=Path("results/summary.json"))
    parser.add_argument("--plot", type=Path)
    args = parser.parse_args()

    summary = summarize(args.raw)
    args.json.parent.mkdir(parents=True, exist_ok=True)
    args.json.write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n",
                         encoding="utf-8")
    print(json.dumps(summary, indent=2, ensure_ascii=False))
    if args.plot:
        args.plot.parent.mkdir(parents=True, exist_ok=True)
        plot(summary, args.raw, args.plot)
        print(f"PLOT {args.plot}")


if __name__ == "__main__":
    main()
