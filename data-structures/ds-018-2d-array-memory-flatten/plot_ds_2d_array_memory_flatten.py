#!/usr/bin/env python3
"""Plot the DS-018 2D array memory layout benchmark.

Input is results/run1.log (or results/bench.log) produced by
data-structures/ds-018-2d-array-memory-flatten.
Every number in the figure is parsed from BENCH / ALLOC summary lines.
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

BENCH_RE = re.compile(
    r"^BENCH shape=(\S+) layout=(\S+) order=(\S+) elements=(\d+) bytes=(\d+) "
    r"rounds=(\d+) reps=(\d+) median_ms=([\d.]+) min_ms=([\w.]+) max_ms=([\w.]+) "
    r"ns_per_elem=([\d.]+) gbps=([\d.]+) checksum=(\d+) verify=(\d+)$"
)
ALLOC_RE = re.compile(
    r"^ALLOC shape=(\S+) layout=(\S+) alloc_calls=(\d+) alloc_bytes=(\d+) "
    r"payload_bytes=(\d+) ptr_array_bytes=(\d+) verify=(\d+)(?: note=\S+)?$"
)

SHAPES = ["512x512", "2048x2048", "4096x4096", "512x8192", "8192x512", "65536x64"]
SHAPE_BYTES = {
    "512x512": 2,
    "2048x2048": 32,
    "4096x4096": 128,
    "512x8192": 32,
    "8192x512": 32,
    "65536x64": 32,
}

# 与站点语义色一致：蓝=连续单块，绿=静态数组，橙=跨步列访问，红=跨步中最差
SERIES = [
    ("flat_row", "row_major", "单块行主序 · 行优先遍历", "#2C7BE5", "o", "-"),
    ("static2d", "row_major", "静态二维数组 · 行优先遍历", "#2E9E6B", "s", "-"),
    ("flat_row", "column_major", "单块行主序 · 列优先遍历", "#E08A1E", "^", "--"),
    ("static2d", "column_major", "静态二维数组 · 列优先遍历", "#C4554D", "D", "--"),
]


def parse_log(log_path):
    bench = {}
    alloc = {}
    for raw in log_path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        m = BENCH_RE.match(line)
        if m:
            bench[(m.group(1), m.group(2), m.group(3))] = {
                "elements": int(m.group(4)),
                "bytes": int(m.group(5)),
                "ns_per_elem": float(m.group(11)),
                "gbps": float(m.group(12)),
                "verify": int(m.group(14)),
            }
            continue
        m = ALLOC_RE.match(line)
        if m:
            alloc[(m.group(1), m.group(2))] = {
                "calls": int(m.group(3)),
                "alloc_bytes": int(m.group(4)),
                "payload_bytes": int(m.group(5)),
                "ptr_array_bytes": int(m.group(6)),
            }
    for shape in SHAPES:
        for layout, order, *_ in SERIES:
            if (shape, layout, order) not in bench:
                raise SystemExit(f"missing BENCH line: {shape} {layout} {order}")
        for layout in ("flat_row", "ptr_pool", "ptr_inorder", "static2d"):
            if (shape, layout) not in alloc:
                raise SystemExit(f"missing ALLOC line: {shape} {layout}")
    return bench, alloc


def render(log_path, output_path, preview_path=None):
    bench, alloc = parse_log(log_path)

    fig, (ax1, ax2) = plt.subplots(
        2, 1, figsize=(7.4, 8.3), dpi=160, gridspec_kw={"height_ratios": [1.12, 1.0]}
    )
    x = list(range(len(SHAPES)))
    x_labels = [f"{s}\n{SHAPE_BYTES[s]} MiB" for s in SHAPES]

    # Panel A: ns per element, log scale, row-major vs column-major on flat and static storage.
    for layout, order, label, color, marker, linestyle in SERIES:
        ys = [bench[(s, layout, order)]["ns_per_elem"] for s in SHAPES]
        ax1.plot(
            x,
            ys,
            color=color,
            marker=marker,
            markersize=4.6,
            linewidth=1.8,
            linestyle=linestyle,
            label=label,
            zorder=3,
        )
        for xi, yi, shape in zip(x, ys, SHAPES):
            if shape != "4096x4096":
                continue
            if layout == "flat_row" and order == "row_major":
                offset, ha = (-4, -15), "right"
            elif layout == "static2d" and order == "row_major":
                offset, ha = (2, 9), "left"
            else:
                offset, ha = (0, 7), "center"
            ax1.annotate(
                f"{yi:.2f}",
                (xi, yi),
                textcoords="offset points",
                xytext=offset,
                ha=ha,
                fontsize=6.6,
                color=color,
            )
    ax1.set_yscale("log")
    ax1.set_xticks(x)
    ax1.set_xticklabels(x_labels, fontsize=8.0)
    ax1.set_xlim(-0.35, len(x) - 0.65)
    ax1.set_ylim(0.5, 40)
    ax1.set_yticks([0.5, 1, 2, 5, 10, 20, 40])
    ax1.set_yticklabels(["0.5", "1", "2", "5", "10", "20", "40"], fontsize=7.8)
    ax1.set_ylabel("每元素耗时（ns/元素，对数轴，越低越好）", fontsize=9)
    ax1.set_xlabel("矩阵形状（行 x 列）与整块数据量", fontsize=9)
    ax1.set_title(
        "A. 行优先遍历对布局不敏感；列优先遍历跨行步长，快慢被拉开",
        fontsize=10.2,
        pad=8,
    )
    ax1.grid(True, which="major", axis="y", linestyle="--", alpha=0.28)
    ax1.spines[["top", "right"]].set_visible(False)
    ax1.legend(
        loc="upper left",
        fontsize=7.2,
        frameon=True,
        facecolor="#FFFFFF",
        edgecolor="#D9E1EC",
        framealpha=0.94,
        ncol=2,
        columnspacing=1.0,
        handlelength=2.2,
    )

    # Panel B: allocation calls per layout, log scale; static array has zero heap calls.
    width = 0.26
    groups = [
        ("flat_row", "单块连续（flat_row / flat_col）", "#2C7BE5", -width),
        ("ptr_pool", "指针数组 + 整块池（ptr_pool）", "#2E9E6B", 0.0),
        ("ptr_inorder", "指针数组逐行 new（ptr_inorder / ptr_shuffled）", "#7A5BD4", width),
    ]
    for layout, label, color, dx in groups:
        ys = [alloc[(s, layout)]["calls"] for s in SHAPES]
        bars = ax2.bar(
            [xi + dx for xi in x],
            ys,
            width=width * 0.92,
            color=color,
            label=label,
            zorder=3,
        )
        for bar, val in zip(bars, ys):
            ax2.annotate(
                f"{val}",
                (bar.get_x() + bar.get_width() / 2, val),
                textcoords="offset points",
                xytext=(0, 3),
                ha="center",
                fontsize=6.4,
                color=color,
            )
    for s in SHAPES:
        calls = alloc[(s, "static2d")]["calls"]
        if calls != 0:
            raise SystemExit(f"static2d expected 0 calls, got {calls}")
    ax2.set_yscale("log")
    ax2.set_xticks(x)
    ax2.set_xticklabels(x_labels, fontsize=8.0)
    ax2.set_xlim(-0.55, len(x) - 0.45)
    ax2.set_ylim(0.8, 400000)
    ax2.set_ylabel("堆分配调用次数（次，对数轴）", fontsize=9)
    ax2.set_xlabel("矩阵形状（行 x 列）与整块数据量", fontsize=9)
    ax2.set_title(
        "B. 堆分配次数：静态数组 0 次，整块池 2 次，逐行 new 要 行数 + 1 次",
        fontsize=10.2,
        pad=8,
    )
    ax2.grid(True, which="major", axis="y", linestyle="--", alpha=0.28)
    ax2.spines[["top", "right"]].set_visible(False)
    ax2.legend(
        loc="upper left",
        fontsize=7.2,
        frameon=True,
        facecolor="#FFFFFF",
        edgecolor="#D9E1EC",
        framealpha=0.94,
        ncol=1,
    )

    fig.suptitle(
        "二维数组内存布局实测：6 种形状 x 6 种布局 x 2 种遍历顺序（GCC 13.3.0 -O2，中位数）",
        fontsize=10.8,
        y=0.992,
    )
    fig.tight_layout(rect=(0, 0, 1, 0.962), h_pad=2.0)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(output_path, bbox_inches="tight")
    if preview_path is not None:
        preview_path.parent.mkdir(parents=True, exist_ok=True)
        fig.savefig(preview_path, dpi=130, bbox_inches="tight")
    plt.close(fig)
    print("saved", output_path)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--log", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--preview", type=Path, default=None)
    args = parser.parse_args()
    render(args.log, args.output, args.preview)


if __name__ == "__main__":
    main()
