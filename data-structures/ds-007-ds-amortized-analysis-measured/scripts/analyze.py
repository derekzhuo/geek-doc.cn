#!/usr/bin/env python3
"""Validate rounds, summarize measured push costs, and plot the amortized timeline."""

import argparse
import csv
import statistics
from collections import defaultdict
from pathlib import Path

import matplotlib.pyplot as plt
from matplotlib.ticker import NullFormatter, ScalarFormatter

BLUE = "#2C7BE5"
RED = "#D9534F"
ORANGE = "#E08A1E"
GREEN = "#2E9E6B"
GRAY = "#5B6B8C"
LIGHT_GRID = "#DCE3EE"


def read_csv(path):
    with path.open(newline="", encoding="utf-8") as handle:
        return list(csv.DictReader(handle))


def write_csv(path, rows):
    if not rows:
        raise ValueError(f"no rows for {path}")
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def summarize_rounds(raw_dir):
    groups = defaultdict(list)
    for path in sorted(raw_dir.glob("batch-*.csv")):
        for row in read_csv(path):
            groups[(row["mode"], int(row["n"]))].append(row)
    timeline_path = raw_dir / "timeline-rounds.csv"
    if timeline_path.exists():
        for row in read_csv(timeline_path):
            groups[(row["mode"], int(row["n"]))].append(row)

    summary = []
    for (mode, n), rows in sorted(groups.items(), key=lambda item: (item[0][1], item[0][0])):
        if len(rows) < 5:
            raise ValueError(f"{mode} n={n}: fewer than 5 rounds")
        totals = [int(row["total_ns"]) for row in rows]
        checksums = {row["checksum"] for row in rows}
        expected = {row["expected_checksum"] for row in rows}
        if len(checksums) != 1 or checksums != expected:
            raise ValueError(f"{mode} n={n}: checksum mismatch")
        for field in ("expansions", "total_moved", "final_capacity", "max_moved"):
            if len({row[field] for row in rows}) != 1:
                raise ValueError(f"{mode} n={n}: nondeterministic {field}")
        first = rows[0]
        median_total = statistics.median(totals)
        moved = int(first["total_moved"])
        summary.append({
            "mode": mode,
            "n": n,
            "rounds": len(rows),
            "min_total_ns": min(totals),
            "median_total_ns": f"{median_total:.0f}",
            "max_total_ns": max(totals),
            "median_ns_per_push": f"{median_total / n:.6f}",
            "expansions": first["expansions"],
            "total_moved": moved,
            "moved_per_push": f"{moved / n:.9f}",
            "final_capacity": first["final_capacity"],
            "max_moved": first["max_moved"],
            "checksum": first["checksum"],
        })
    return summary


def summarize_expansions(results_dir):
    path = results_dir / "expansions.csv"
    if not path.exists():
        return []
    groups = defaultdict(list)
    for row in read_csv(path):
        groups[int(row["op_index"])].append(row)
    output = []
    for op_index, rows in sorted(groups.items()):
        elapsed = [int(row["elapsed_ns"]) for row in rows]
        first = rows[0]
        output.append({
            "op_index": op_index,
            "rounds": len(rows),
            "moved_elements": first["moved"],
            "old_capacity": first["old_capacity"],
            "new_capacity": first["new_capacity"],
            "min_elapsed_ns": min(elapsed),
            "median_elapsed_ns": f"{statistics.median(elapsed):.0f}",
            "max_elapsed_ns": max(elapsed),
        })
    write_csv(results_dir / "expansion-summary.csv", output)
    return output


def write_summary_markdown(path, summary, expansions, timer_median):
    lines = [
        "# 自动汇总的实测结果",
        "",
        f"空计时区间的 7 轮中位数为 {timer_median:.3f} ns；它只是时钟读取参考，不是 push 成本。",
        "",
        "## 整轮不插桩 batch 与逐次插桩 timeline",
        "",
        "每轮都重新从容量 8 的手写数组开始；初始分配不计入。耗时中位数由各轮总时间计算。",
        "",
        "| mode | n | rounds | median ns/push | total moved | moved/push | expansions | final cap |",
        "|---|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for row in summary:
        lines.append(
            f"| {row['mode']} | {row['n']} | {row['rounds']} | "
            f"{float(row['median_ns_per_push']):.3f} | {row['total_moved']} | "
            f"{float(row['moved_per_push']):.6f} | {row['expansions']} | "
            f"{row['final_capacity']} |"
        )
    lines += [
        "",
        "## 扩容事件",
        "",
        "| op index | moved | old -> new cap | median elapsed ns | min-max ns |",
        "|---:|---:|---:|---:|---:|",
    ]
    for row in expansions:
        lines.append(
            f"| {row['op_index']} | {row['moved_elements']} | "
            f"{row['old_capacity']} -> {row['new_capacity']} | "
            f"{row['median_elapsed_ns']} | {row['min_elapsed_ns']}-{row['max_elapsed_ns']} |"
        )
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def plot_timeline(timeline_path, output_path, timer_median):
    rows = read_csv(timeline_path)
    if not rows:
        raise ValueError("empty timeline")
    op = [int(row["op_index"]) for row in rows]
    op_ns = [float(row["median_op_ns"]) for row in rows]
    cum_ns = [float(row["median_cumulative_ns_per_push"]) for row in rows]
    moved_avg = [float(row["cumulative_moved_per_push"]) for row in rows]
    expand_x = [int(row["op_index"]) for row in rows if row["is_expansion"] == "1"]
    expand_y = [float(row["median_op_ns"]) for row in rows if row["is_expansion"] == "1"]
    expand_moved = {
        int(row["op_index"]): int(row["moved_elements"])
        for row in rows if row["is_expansion"] == "1"
    }

    plt.rcParams.update({
        "font.sans-serif": ["PingFang SC", "Arial Unicode MS", "DejaVu Sans"],
        "axes.unicode_minus": False,
        "font.size": 11,
        "axes.titleweight": "semibold",
        "svg.fonttype": "path",
    })
    fig, axes = plt.subplots(3, 1, figsize=(10.5, 10.2), sharex=True)
    fig.subplots_adjust(hspace=0.18)

    ax = axes[0]
    ax.plot(op, op_ns, color=BLUE, linewidth=0.8, alpha=0.72,
            label="单次 push 测量区间（7 轮同位置中位数）")
    ax.scatter(expand_x, expand_y, s=28, color=RED, zorder=4,
               label="发生扩容的 push")
    ax.axhline(timer_median, color=GRAY, linestyle="--", linewidth=1.1,
               label=f"空计时区间中位 {timer_median:.1f} ns")
    largest_index = max(expand_x, key=lambda x: expand_y[expand_x.index(x)])
    largest_y = expand_y[expand_x.index(largest_index)]
    ax.annotate(
        f"第 {largest_index:,} 次：搬运 {expand_moved[largest_index]:,} 个\n"
        f"中位 {largest_y / 1000:.1f} μs",
        xy=(largest_index, largest_y),
        xytext=(0.56, 0.78), textcoords="axes fraction",
        arrowprops={"arrowstyle": "->", "color": RED, "lw": 1.0},
        color=RED, fontsize=10,
    )
    ax.set_yscale("log")
    ax.set_ylabel("每次区间 / ns（对数）")
    ax.set_title("单次扩容尖峰与累计平均是三种不同口径", loc="left", fontsize=15)
    ax.legend(loc="upper left", frameon=False, fontsize=9.5)
    ax.grid(True, which="both", color=LIGHT_GRID, linewidth=0.6, alpha=0.8)

    ax = axes[1]
    ax.plot(op, cum_ns, color=ORANGE, linewidth=1.5)
    ax.set_yscale("log")
    ax.yaxis.set_major_formatter(ScalarFormatter())
    ax.yaxis.set_minor_formatter(NullFormatter())
    ax.set_ylabel("累计 ns/push（对数）")
    ax.grid(True, which="both", color=LIGHT_GRID, linewidth=0.6, alpha=0.8)

    ax = axes[2]
    ax.plot(op, moved_avg, color=GREEN, linewidth=1.7,
            label="累计搬运元素数 / 已执行 push 数")
    ax.axhline(1.0, color=BLUE, linestyle="--", linewidth=1.0)
    ax.axhline(2.0, color=RED, linestyle="--", linewidth=1.0)
    right_label_x = op[-1] * 2.3
    ax.text(right_label_x, 1.0, "1", color=BLUE, va="center", fontsize=10)
    ax.text(right_label_x, 2.0, "2", color=RED, va="center", fontsize=10)
    final_x = op[-1]
    final_y = moved_avg[-1]
    ax.scatter([final_x], [final_y], color=GREEN, s=30, zorder=4)
    ax.annotate(f"n={final_x:,}\n{final_y:.5f}", xy=(final_x, final_y),
                xytext=(12, 20), textcoords="offset points",
                arrowprops={"arrowstyle": "->", "color": GREEN, "lw": 1.0},
                color=GREEN, fontsize=10,
                bbox={"boxstyle": "round,pad=0.2", "fc": "white", "ec": "none", "alpha": 0.88})
    ax.set_ylim(0, 2.25)
    ax.set_ylabel("累计搬运 / push")
    ax.set_xlabel("第几次 push（横轴为对数刻度）")
    ax.grid(True, color=LIGHT_GRID, linewidth=0.6, alpha=0.8)
    ax.legend(loc="upper left", frameon=False, fontsize=10)

    axes[-1].set_xscale("log")
    axes[-1].set_xlim(1, op[-1] * 4.0)
    fig.text(
        0.01, 0.005,
        "数据：容量从 8 开始、满后翻倍；每次扩容显式复制旧元素。"
        "同位置耗时取 7 轮中位数，搬运次数为确定性计数。",
        fontsize=9.5, color=GRAY,
    )
    fig.savefig(output_path, format="svg", bbox_inches="tight", facecolor="white")
    plt.close(fig)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("raw_dir", type=Path)
    parser.add_argument("--results-dir", type=Path, required=True)
    parser.add_argument("--plot", type=Path, required=True)
    args = parser.parse_args()

    summary = summarize_rounds(args.raw_dir)
    write_csv(args.results_dir / "summary.csv", summary)
    expansions = summarize_expansions(args.results_dir)

    timer_rows = read_csv(args.raw_dir / "timer.csv")
    timer_values = [float(row["ns_per_empty_interval"]) for row in timer_rows]
    timer_median = statistics.median(timer_values)
    write_summary_markdown(args.results_dir / "summary.md", summary, expansions, timer_median)

    plot_timeline(args.results_dir / "timeline.csv", args.plot, timer_median)

    timeline = read_csv(args.results_dir / "timeline.csv")
    by_op = {int(row["op_index"]): row for row in timeline}
    final = timeline[-1]
    after_big = by_op[32769]
    ordinary = [float(row["median_op_ns"]) for row in timeline
                if row["is_expansion"] == "0"]
    baseline = statistics.median(ordinary)
    biggest = max(expansions, key=lambda row: int(row["median_elapsed_ns"]))
    print(f"ANALYSIS rounds={len(summary)} groups timer_median_ns={timer_median:.3f}")
    print(f"ANALYSIS ordinary_median_op_ns={baseline:.3f}")
    print(f"ANALYSIS max_expansion op={biggest['op_index']} "
          f"moved={biggest['moved_elements']} "
          f"median_ns={biggest['median_elapsed_ns']} "
          f"min_ns={biggest['min_elapsed_ns']} max_ns={biggest['max_elapsed_ns']}")
    print(f"ANALYSIS after_big_expansion op=32769 "
          f"cumulative_moved_per_push={after_big['cumulative_moved_per_push']} "
          f"median_cumulative_ns={after_big['median_cumulative_ns_per_push']}")
    print(f"ANALYSIS final n={final['op_index']} "
          f"cumulative_moved={final['cumulative_moved']} "
          f"moved_per_push={final['cumulative_moved_per_push']} "
          f"median_cumulative_ns={final['median_cumulative_ns_per_push']}")
    for row in summary:
        if row["mode"] == "batch":
            print(f"BATCH n={row['n']} median_ns_push={row['median_ns_per_push']} "
                  f"range_ns={row['min_total_ns']}-{row['max_total_ns']} "
                  f"moved_per_push={row['moved_per_push']}")


if __name__ == "__main__":
    main()
