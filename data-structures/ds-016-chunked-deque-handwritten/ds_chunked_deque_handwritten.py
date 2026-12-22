#!/usr/bin/env python3
"""Plot the DS-016 chunked-deque / std::deque / std::list / std::vector end-op benchmark.

Input is results/run1.log produced by data-structures/ds-016-chunked-deque-handwritten.
Every number in the figure is parsed from the BENCH summary lines; nothing is hardcoded.
"""

import argparse
import re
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

COLORS = {
    "chunk_deque": "#2C7BE5",
    "std_deque": "#86B6EF",
    "std_list": "#EB6834",
    "std_vector": "#C4554D",
}
LABELS = {
    "chunk_deque": "手写分块 deque",
    "std_deque": "std::deque",
    "std_list": "std::list",
    "std_vector": "std::vector 头插",
}
ORDER = ["chunk_deque", "std_deque", "std_list", "std_vector"]
BENCH_RE = re.compile(
    r"^BENCH n=(\d+) workload=(\w+) struct=(\w+) k=(\d+) ops_per_round=(\d+) "
    r"rounds=(\d+) ns_per_op_mean=([\d.]+) min=([\d.]+) max=([\d.]+) total_ms=([\d.]+)$"
)


def format_ns(v):
    if v >= 1000:
        return f"{v / 1000:.1f}µs"
    return f"{v:.2f}ns"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--log", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()

    rows = []
    for line in args.log.read_text(encoding="utf-8").splitlines():
        m = BENCH_RE.match(line.strip())
        if m:
            rows.append(
                {
                    "n": int(m.group(1)),
                    "workload": m.group(2),
                    "struct": m.group(3),
                    "ns": float(m.group(7)),
                }
            )
    if not rows:
        raise SystemExit("no BENCH lines parsed")
    data = {(r["n"], r["workload"], r["struct"]): r["ns"] for r in rows}

    sizes = sorted({r["n"] for r in rows})
    workloads = ["front", "back", "mixed"]
    workload_labels = ["队头 push+pop", "队尾 push+pop", "两端混合"]
    fig, axes = plt.subplots(2, 1, figsize=(7.6, 8.2), dpi=160)
    bar_w = 0.2
    offsets = [-1.5, -0.5, 0.5, 1.5]

    for ax, n in zip(axes, sizes):
        for wi, w in enumerate(workloads):
            for si, struct in enumerate(ORDER):
                v = data.get((n, w, struct))
                if v is None:
                    continue
                x = wi + offsets[si] * bar_w
                ax.bar(
                    x,
                    v,
                    width=bar_w * 0.92,
                    color=COLORS[struct],
                    label=LABELS[struct] if wi == 0 else None,
                )
                ax.text(
                    x,
                    v * 1.15,
                    format_ns(v),
                    ha="center",
                    va="bottom",
                    rotation=90,
                    fontsize=6.0,
                    color="#3C4452",
                )
        ax.set_yscale("log")
        ax.set_ylim(0.6, 2e8)
        ax.set_yticks([1, 10, 100, 1000, 10000, 100000, 1000000])
        ax.set_yticklabels(["1ns", "10ns", "100ns", "1µs", "10µs", "100µs", "1ms"])
        ax.set_xticks(range(len(workloads)))
        ax.set_xticklabels(workload_labels, fontsize=9)
        ax.set_title(f"n = {n:,}（预填充 n 个 uint64_t 后计时）", fontsize=10.5, pad=8)
        ax.set_ylabel("每次操作平均耗时（ns/op，对数轴）", fontsize=9.2)
        ax.grid(True, axis="y", linestyle="--", alpha=0.28)
        ax.spines[["top", "right"]].set_visible(False)

    handles, labels = axes[0].get_legend_handles_labels()
    fig.legend(handles, labels, loc="upper center", ncol=2, frameon=False,
               fontsize=9.2, bbox_to_anchor=(0.5, 0.955))
    fig.suptitle(
        "两端操作实测：手写分块 deque / std::deque / std::list / std::vector 头插（GCC 13.3.0 -O2）",
        fontsize=11.6,
        y=1.0,
    )
    fig.tight_layout(rect=(0, 0, 1, 0.90), h_pad=1.6)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(args.output, bbox_inches="tight")
    print("saved", args.output)


if __name__ == "__main__":
    main()
