#!/usr/bin/env python3
import csv
import sys
from pathlib import Path

import matplotlib.pyplot as plt


def load(path):
    with Path(path).open(newline="") as handle:
        return {row["node"]: int(row["toggles"]) for row in csv.DictReader(handle)}


def main():
    result_dir = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    output = Path(sys.argv[2] if len(sys.argv) > 2 else "activity.svg")
    ce = load(result_dir / "ce.csv")
    gated = load(result_dir / "gated.csv")
    nodes = ["clk", "gclk"] + [f"d{i}" for i in range(4)] + [f"q{i}" for i in range(4)] + [f"inv{i}" for i in range(4)]

    plt.rcParams["font.sans-serif"] = ["PingFang SC", "Arial Unicode MS", "DejaVu Sans"]
    plt.rcParams["axes.unicode_minus"] = False
    fig, ax = plt.subplots(figsize=(9.2, 4.8))
    x = list(range(len(nodes)))
    width = 0.37
    ce_values = [ce[n] for n in nodes]
    gated_values = [gated[n] for n in nodes]
    bars_ce = ax.bar([v - width / 2 for v in x], ce_values, width, label="时钟使能（CE）", color="#2C7BE5")
    bars_gated = ax.bar([v + width / 2 for v in x], gated_values, width, label="低电平锁存门控", color="#E08A1E")
    ax.set_title("同一 32 拍工作负载下的逐节点翻转计数")
    ax.set_ylabel("一次逻辑值变化计为 1 次 toggle")
    ax.set_xticks(x, nodes)
    ax.set_ylim(0, max(ce_values) * 1.22)
    ax.grid(axis="y", linestyle="--", alpha=0.25)
    ax.spines[["top", "right"]].set_visible(False)
    ax.legend(frameon=False, loc="upper right")
    ax.bar_label(bars_ce, fontsize=8, padding=2)
    ax.bar_label(bars_gated, fontsize=8, padding=2)
    fig.text(0.01, 0.01, "数据源：results/ce.csv 与 results/gated.csv；仅表示本 RTL 模型的相对活动计数", fontsize=9, color="#5B6B8C")
    fig.tight_layout(rect=(0, 0.04, 1, 1))
    output.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(output, format="svg", bbox_inches="tight")
    print(f"PLOT_WRITTEN output={output} source_ce={result_dir / 'ce.csv'} source_gated={result_dir / 'gated.csv'}")


if __name__ == "__main__":
    main()
