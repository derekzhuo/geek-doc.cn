#!/usr/bin/env python3
import argparse
import csv
from collections import Counter

import matplotlib.pyplot as plt


def read_rows(path):
    with open(path, newline="", encoding="utf-8") as handle:
        return list(csv.DictReader(handle))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--seeds", default="results/normal-seeds.csv")
    parser.add_argument("--rings", default="results/normal-rings.csv")
    parser.add_argument("--output", default="rings.svg")
    args = parser.parse_args()

    seeds = read_rows(args.seeds)
    rings = [row for row in read_rows(args.rings) if int(row["ring_id"]) != 0]
    assert len(seeds) == 32
    assert len(rings) == 4
    for config in ("primitive", "nonprimitive"):
        assert sum(int(row["seed"]) != 0 for row in seeds if row["config"] == config) == 15
        assert sum(int(row["members"]) for row in rings if row["config"] == config) == 15

    plt.rcParams["font.sans-serif"] = ["PingFang SC", "Arial Unicode MS", "sans-serif"]
    plt.rcParams["axes.unicode_minus"] = False
    plt.rcParams["svg.fonttype"] = "path"
    blue = "#2C7BE5"
    light_blue = "#8AB6F2"
    grid = "#DCE6F2"

    fig, (ax_rings, ax_periods) = plt.subplots(1, 2, figsize=(7.4, 4.5), gridspec_kw={"width_ratios": [1.15, 1]})
    labels = ["本原\n环1", "非本原\n环1", "非本原\n环3", "非本原\n环15"]
    ordered_rings = sorted(rings, key=lambda row: (0 if row["config"] == "primitive" else 1, int(row["ring_id"])))
    members = [int(row["members"]) for row in ordered_rings]
    periods = [int(row["period"]) for row in ordered_rings]
    colors = [blue] + [light_blue] * 3
    bars = ax_rings.bar(labels, members, color=colors, width=0.66)
    for bar, count, period in zip(bars, members, periods):
        ax_rings.text(bar.get_x() + bar.get_width() / 2, count + 0.35, f"{count}态 / {period}步", ha="center", va="bottom", fontsize=9)
    ax_rings.set_title("非零状态吸引环")
    ax_rings.set_ylabel("环内状态数")
    ax_rings.set_ylim(0, 18)
    ax_rings.grid(axis="y", color=grid, linewidth=0.7)
    ax_rings.set_axisbelow(True)

    period_values = [1, 7, 15]
    primitive_seeds = [row for row in seeds if row["config"] == "primitive" and int(row["seed"]) != 0]
    nonprimitive_seeds = [row for row in seeds if row["config"] == "nonprimitive" and int(row["seed"]) != 0]
    primitive_counts = Counter(int(row["period"]) for row in primitive_seeds)
    nonprimitive_counts = Counter(int(row["period"]) for row in nonprimitive_seeds)
    x = range(len(period_values))
    width = 0.34
    bars1 = ax_periods.bar([value - width / 2 for value in x], [primitive_counts[p] for p in period_values], width, label="本原", color=blue)
    bars2 = ax_periods.bar([value + width / 2 for value in x], [nonprimitive_counts[p] for p in period_values], width, label="非本原", color=light_blue)
    ax_periods.set_xticks(list(x), [str(value) for value in period_values])
    ax_periods.set_xlabel("初态所在环的周期（步）")
    ax_periods.set_ylabel("初态数量")
    ax_periods.set_title("15个非零初态的周期分布")
    ax_periods.set_ylim(0, 17)
    ax_periods.grid(axis="y", color=grid, linewidth=0.7)
    ax_periods.set_axisbelow(True)
    ax_periods.legend(frameon=False, loc="upper left")
    for bars_group in (bars1, bars2):
        for bar in bars_group:
            if bar.get_height() > 0:
                ax_periods.text(bar.get_x() + bar.get_width() / 2, bar.get_height() + 0.3, str(int(bar.get_height())), ha="center", fontsize=9)

    for axis in (ax_rings, ax_periods):
        axis.spines["top"].set_visible(False)
        axis.spines["right"].set_visible(False)
    fig.suptitle("4位右移 Fibonacci LFSR：反馈抽头改变环分区", fontsize=14, color="#1F2D3D")
    fig.text(0.5, 0.01, "数据：Icarus Verilog 全16初态穷举；本图仅统计非零状态", ha="center", fontsize=8, color="#5B6B8C")
    fig.tight_layout(rect=(0, 0.05, 1, 0.93))
    fig.savefig(args.output, format="svg", bbox_inches="tight")
    print(f"PLOT_OK output={args.output} ring_members={members} primitive_periods={dict(primitive_counts)} nonprimitive_periods={dict(nonprimitive_counts)}")


if __name__ == "__main__":
    main()
