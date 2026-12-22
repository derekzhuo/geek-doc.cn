#!/usr/bin/env python3
"""Plot the DS-014 vector/list insert-erase benchmark from its real CSV results.

Inputs are main-5rounds.csv and sweep-3rounds.csv produced by
data-structures/ds-014-vector-insert-erase-cost in the public experiment repo.
No measured value is hardcoded in this script.
"""

import argparse
import csv
from collections import defaultdict
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib import font_manager

for candidate in ["PingFang SC", "Hiragino Sans GB", "Heiti SC", "Arial Unicode MS"]:
    if any(font.name == candidate for font in font_manager.fontManager.ttflist):
        plt.rcParams["font.sans-serif"] = [candidate]
        break
plt.rcParams["axes.unicode_minus"] = False

BLUE = "#2C7BE5"
LIGHT_BLUE = "#86B6EF"
ORANGE = "#EB6834"
GREEN = "#1BAF7A"
GRAY = "#5B6B8C"


def read_csv(path):
    with path.open(newline="", encoding="utf-8") as handle:
        return list(csv.DictReader(handle))


def mean_of(values):
    return sum(values) / len(values)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results-dir", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()

    main_rows = read_csv(args.results_dir / "main-5rounds.csv")
    sweep_rows = read_csv(args.results_dir / "sweep-3rounds.csv")

    # Left panel: mean pair ns/op over 5 rounds, grouped by (n, position, container)
    groups = defaultdict(list)
    for row in main_rows:
        if row["mode"] == "main":
            key = (int(row["n"]), row["position"], row["container"])
            groups[key].append(float(row["pair_ns_per_op"]))

    positions = ["head", "middle", "tail"]
    pos_labels = ["头部", "中部", "尾部"]
    sizes = [100000, 1000000]
    bar_w = 0.34
    step = 0.98

    fig, (ax_bar, ax_sweep) = plt.subplots(1, 2, figsize=(10.6, 4.6), dpi=160)

    # Two sub-groups on the x axis, one per size; log scale spans 75ns..17ms.
    centers = [0.0, 2.4]
    for s_idx, n in enumerate(sizes):
        cx = centers[s_idx]
        for p_idx, pos in enumerate(positions):
            x = cx + (p_idx - 1) * step
            v = mean_of(groups[(n, pos, "vector")])
            l = mean_of(groups[(n, pos, "list")])
            ax_bar.bar(x - bar_w / 2, v, width=bar_w, color=BLUE,
                       label="vector" if s_idx == 0 and p_idx == 0 else None)
            ax_bar.bar(x + bar_w / 2, l, width=bar_w, color=ORANGE,
                       label="list" if s_idx == 0 and p_idx == 0 else None)
            ax_bar.text(x - bar_w / 2, v * 1.18,
                        f"{v / 1000:.1f}µs" if v >= 1000 else f"{v:.0f}ns",
                        ha="center", va="bottom", fontsize=7.0, color="#3C4452",
                        bbox=dict(facecolor="white", edgecolor="none", alpha=0.72, pad=0.4))
            ax_bar.text(x + bar_w / 2, l * 1.18,
                        f"{l / 1000:.1f}µs" if l >= 1000 else f"{l:.0f}ns",
                        ha="center", va="bottom", fontsize=7.0, color="#3C4452",
                        bbox=dict(facecolor="white", edgecolor="none", alpha=0.72, pad=0.4))
        # position labels under each size group, outside the axes area
        for p_idx, lab in enumerate(pos_labels):
            x = cx + (p_idx - 1) * step
            ax_bar.text(x, -0.055, lab, ha="center", va="top", fontsize=8.0,
                        color=GRAY, transform=ax_bar.get_xaxis_transform())
        ax_bar.text(cx, -0.145, f"n = {n:,}", ha="center", va="top",
                    fontsize=9.2, color="#2C3545", transform=ax_bar.get_xaxis_transform())

    ax_bar.set_yscale("log")
    ax_bar.set_ylim(20, 2e8)
    ax_bar.set_yticks([100, 1000, 10000, 100000, 1000000, 10000000, 100000000])
    ax_bar.set_yticklabels(["100ns", "1µs", "10µs", "100µs", "1ms", "10ms", "100ms"])
    ax_bar.set_xticks([])
    ax_bar.set_ylabel("一次插入 + 一次删除的平均耗时（对数轴）", fontsize=9.5)
    ax_bar.set_title("三位置对照：vector 与 list 的 5 轮均值", fontsize=11, pad=8)
    ax_bar.grid(True, axis="y", linestyle="--", alpha=0.28)
    ax_bar.spines[["top", "right", "bottom"]].set_visible(False)
    ax_bar.legend(frameon=False, fontsize=9, loc="upper left")

    # Right panel: position sweep, mean pair ns/op over 3 rounds, two sizes.
    sweep = defaultdict(list)
    for row in sweep_rows:
        if row["mode"] == "sweep":
            key = (int(row["n"]), int(row["index"]), row["container"])
            sweep[key].append(float(row["pair_ns_per_op"]))

    for s_idx, n in enumerate(sizes):
        idxs = sorted({idx for (nn, idx, _) in sweep if nn == n})
        vx = [idx / n * 100 for idx in idxs]
        vy = [mean_of(sweep[(n, idx, "vector")]) / 1000.0 for idx in idxs]
        ly = [mean_of(sweep[(n, idx, "list")]) / 1000.0 for idx in idxs]
        color = BLUE if s_idx == 0 else GREEN
        lcolor = LIGHT_BLUE if s_idx == 0 else ORANGE
        style = "-" if s_idx == 0 else "--"
        ax_sweep.plot(vx, vy, color=color, linestyle=style, linewidth=2.0,
                      marker="o", markersize=3.2,
                      label=f"vector n={n:,}")
        ax_sweep.plot(vx, ly, color=lcolor, linestyle=style, linewidth=2.0,
                      marker="s", markersize=3.2,
                      label=f"list n={n:,}")

    ax_sweep.set_yscale("log")
    ax_sweep.set_ylim(0.03, 30000)
    ax_sweep.set_yticks([0.1, 1, 10, 100, 1000, 10000])
    ax_sweep.set_yticklabels(["0.1µs", "1µs", "10µs", "100µs", "1ms", "10ms"])
    ax_sweep.set_xlim(-2, 102)
    ax_sweep.set_xlabel("固定插入/删除位置占 n 的比例（%）", fontsize=9.5)
    ax_sweep.set_ylabel("一次插入 + 删除（µs，对数轴）", fontsize=9.5)
    ax_sweep.set_title("位置扫描：交叉点落在头部前 25% 以内", fontsize=11, pad=8)
    ax_sweep.grid(True, which="both", linestyle="--", alpha=0.25)
    ax_sweep.spines[["top", "right"]].set_visible(False)
    ax_sweep.legend(frameon=False, fontsize=8.0, loc="lower left", bbox_to_anchor=(0.10, 0.12))

    fig.suptitle("std::vector 与 std::list 在头/中/尾插删的实测成本（uint64_t，GCC 13.3.0 -O2）",
                 fontsize=12.3, y=1.02)
    fig.tight_layout()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(args.output, bbox_inches="tight")
    print("saved", args.output)


if __name__ == "__main__":
    main()
