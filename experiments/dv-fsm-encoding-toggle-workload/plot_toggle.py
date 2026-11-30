#!/usr/bin/env python3
"""Plot only values loaded from independently generated CSV files."""

import csv
import sys
from collections import defaultdict
from pathlib import Path

import matplotlib.pyplot as plt

plt.rcParams["font.sans-serif"] = ["PingFang SC", "Arial Unicode MS", "sans-serif"]
plt.rcParams["axes.unicode_minus"] = False

NAMES = ["IDLE", "FETCH", "DECODE", "EXECUTE", "WRITE", "WAIT"]
LABELS = {"binary": "二进制", "gray": "格雷", "onehot": "独热"}
COLORS = {"binary": "#2C7BE5", "gray": "#E08A1E", "onehot": "#7A5BD4"}


def main():
    results = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    output = Path(sys.argv[2] if len(sys.argv) > 2 else "toggle_workload.svg")
    with (results / "summary.csv").open(newline="", encoding="utf-8") as handle:
        summary = list(csv.DictReader(handle))

    grouped = defaultdict(lambda: defaultdict(int))
    pair_order = []
    for encoding in ("binary", "gray", "onehot"):
        with (results / f"{encoding}.csv").open(newline="", encoding="utf-8") as handle:
            for row in csv.DictReader(handle):
                pair = f"{NAMES[int(row['from_id'])]}→{NAMES[int(row['to_id'])]}"
                if pair not in pair_order:
                    pair_order.append(pair)
                grouped[pair][encoding] += int(row["hamming"])

    fig, (ax_total, ax_pairs) = plt.subplots(
        2, 1, figsize=(9, 8), gridspec_kw={"height_ratios": [1, 1.7]}
    )
    totals = [int(row["total_hamming"]) for row in summary]
    encodings = [row["encoding"] for row in summary]
    bars = ax_total.bar([LABELS[name] for name in encodings], totals,
                        color=[COLORS[name] for name in encodings], width=0.58)
    ax_total.bar_label(bars, padding=4)
    ax_total.set_ylim(0, max(totals) * 1.22)
    ax_total.set_ylabel("40 次转移的状态位 Hamming 距离合计")
    ax_total.set_title("同一加权轨迹下，编码没有脱离工作负载的固定名次")
    ax_total.spines[["top", "right"]].set_visible(False)
    ax_total.grid(axis="y", alpha=0.2)

    x = list(range(len(pair_order)))
    width = 0.25
    for offset, encoding in enumerate(("binary", "gray", "onehot")):
        values = [grouped[pair][encoding] for pair in pair_order]
        ax_pairs.bar([value + (offset - 1) * width for value in x], values,
                     width=width, label=LABELS[encoding], color=COLORS[encoding])
    ax_pairs.set_xticks(x, pair_order, rotation=24, ha="right")
    ax_pairs.set_ylabel("该转移种类的加权位变化数")
    ax_pairs.set_title("逐转移分解：差异来自访问次数与码字的共同作用")
    ax_pairs.legend(frameon=False, ncol=3)
    ax_pairs.spines[["top", "right"]].set_visible(False)
    ax_pairs.grid(axis="y", alpha=0.2)
    fig.tight_layout()
    fig.savefig(output, format="svg", bbox_inches="tight")
    print(f"PLOT_WRITTEN path={output} source=summary.csv_and_raw_csv")


if __name__ == "__main__":
    main()
