#!/usr/bin/env python3
"""Plot the DS-017 small-buffer optimization benchmark.

Input is results/run1.log produced by data-structures/ds-017-small-buffer-optimization.
Every number in the figure is parsed from MATRIX / STDVEC summary lines.
"""

import argparse
import re
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib import font_manager
from matplotlib.colors import ListedColormap

for candidate in ["PingFang SC", "Hiragino Sans GB", "Heiti SC", "Arial Unicode MS"]:
    if any(font.name == candidate for font in font_manager.fontManager.ttflist):
        plt.rcParams["font.sans-serif"] = [candidate]
        break
plt.rcParams["axes.unicode_minus"] = False

MATRIX_RE = re.compile(
    r"^MATRIX N=(\d+) inline_bytes=(\d+) k=(\d+) object_bytes=(\d+) "
    r"mean_ns_per_op=([\d.]+) min=([\d.]+) max=([\d.]+) "
    r"allocs_per_lifecycle=(\d+) frees_per_lifecycle=(\d+) verify=(\d+)$"
)
STDVEC_RE = re.compile(
    r"^STDVEC k=(\d+) mean_ns_per_op=([\d.]+) min=([\d.]+) max=([\d.]+) "
    r"allocs_per_lifecycle=(\d+) verify=(\d+)$"
)

THRESHOLDS = [0, 2, 4, 8, 16]
COLORS = {
    0: "#C4554D",
    2: "#2C7BE5",
    4: "#2E9E6B",
    8: "#7A5BD4",
    16: "#E08A1E",
}
PAYLOAD_ORDER = [1, 2, 4, 8, 12, 16]


def parse_log(log_path):
    matrix = {}
    stdvec = {}
    for raw in log_path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        m = MATRIX_RE.match(line)
        if m:
            n = int(m.group(1))
            k = int(m.group(3))
            matrix[(n, k)] = {
                "inline_bytes": int(m.group(2)),
                "object_bytes": int(m.group(4)),
                "ns": float(m.group(5)),
                "min": float(m.group(6)),
                "max": float(m.group(7)),
                "allocs": int(m.group(8)),
            }
            continue
        m = STDVEC_RE.match(line)
        if m:
            k = int(m.group(1))
            stdvec[k] = {"ns": float(m.group(2)), "allocs": int(m.group(5))}
    if not matrix or not stdvec:
        raise SystemExit("no MATRIX / STDVEC lines parsed")
    return matrix, stdvec


def render(log_path, output_path, preview_path=None):
    matrix, stdvec = parse_log(log_path)

    fig, (ax1, ax2) = plt.subplots(
        2, 1, figsize=(7.4, 8.6), dpi=160, gridspec_kw={"height_ratios": [1.05, 1.0]}
    )
    x = list(range(len(PAYLOAD_ORDER)))
    x_labels = [f"{k} 个\n{k * 8} B" for k in PAYLOAD_ORDER]

    # Panel A: lifecycle time curves.
    for n in THRESHOLDS:
        ys = [matrix[(n, k)]["ns"] for k in PAYLOAD_ORDER]
        obj = matrix[(n, 1)]["object_bytes"]
        ax1.plot(
            x,
            ys,
            color=COLORS[n],
            marker="o",
            markersize=4.5,
            linewidth=1.9,
            label=f"N={n}（{n * 8} B 内联，对象 {obj} B）",
            zorder=3 if n != 0 else 4,
        )
        for xi, yi, k in zip(x, ys, PAYLOAD_ORDER):
            if n == 0:
                show = True
            elif n == 2 and k == 2:
                show = True
            elif n == 4 and k == 4:
                show = True
            elif n == 8 and k == 8:
                show = True
            elif n == 16 and k in (12, 16):
                show = True
            else:
                show = False
            if not show:
                continue
            ax1.annotate(
                f"{yi:.1f}",
                (xi, yi),
                textcoords="offset points",
                xytext=(0, -12 if n == 0 else 7),
                ha="center",
                fontsize=6.6,
                color=COLORS[n],
            )
    ys = [stdvec[k]["ns"] for k in PAYLOAD_ORDER]
    ax1.plot(
        x,
        ys,
        color="#8A94A6",
        linestyle="--",
        linewidth=1.4,
        marker="s",
        markersize=3.5,
        label="std::vector（参照，始终堆分配）",
        zorder=2,
    )
    for xi, yi in zip(x, ys):
        ax1.annotate(
            f"{yi:.1f}",
            (xi, yi),
            textcoords="offset points",
            xytext=(0, 6),
            ha="center",
            fontsize=6.2,
            color="#6B7688",
        )

    ax1.set_xticks(x)
    ax1.set_xticklabels(x_labels, fontsize=8.4)
    ax1.set_xlim(-0.35, len(x) - 0.65)
    ax1.set_ylim(0, 330)
    ax1.set_ylabel("单次生命周期耗时（ns/次，越低越好）", fontsize=9)
    ax1.set_title(
        "A. 构造 + 追加 k 个 uint64_t + 求和 + 析构：覆盖阈值后耗时骤降",
        fontsize=10.2,
        pad=8,
    )
    ax1.grid(True, axis="y", linestyle="--", alpha=0.28)
    ax1.spines[["top", "right"]].set_visible(False)
    ax1.legend(
        loc="upper left",
        fontsize=7.1,
        frameon=True,
        facecolor="#FFFFFF",
        edgecolor="#D9E1EC",
        framealpha=0.94,
        ncol=1,
    )

    # Panel B: allocation count matrix as annotated heatmap.
    alloc_grid = [[matrix[(n, k)]["allocs"] for k in PAYLOAD_ORDER] for n in THRESHOLDS]
    cmap = ListedColormap(
        ["#DDF3E7", "#FFF4D6", "#FDE6C8", "#F9D3B8", "#F2BCAE", "#E9A6A0"]
    )
    im = ax2.imshow(alloc_grid, cmap=cmap, vmin=-0.5, vmax=5.5, aspect="auto")
    for row, n in enumerate(THRESHOLDS):
        for col, k in enumerate(PAYLOAD_ORDER):
            count = alloc_grid[row][col]
            label = f"{count} 次" if count else "0 次"
            ax2.text(
                col,
                row,
                label,
                ha="center",
                va="center",
                fontsize=9.2,
                color="#1F5E44" if count == 0 else "#5A2A2A",
                fontweight="bold" if count == 0 else "normal",
            )
    ax2.set_xticks(x)
    ax2.set_xticklabels(x_labels, fontsize=8.4)
    ax2.set_yticks(range(len(THRESHOLDS)))
    ax2.set_yticklabels(
        [f"N={n}\n对象 {matrix[(n, 1)]['object_bytes']} B" for n in THRESHOLDS],
        fontsize=8.2,
    )
    ax2.set_xlabel("每次生命周期的负载大小（元素个数 / 字节数）", fontsize=9)
    ax2.set_ylabel("内联容量阈值 N", fontsize=9)
    ax2.set_title(
        "B. 每次生命周期的堆分配次数：N ≥ k 的格子归零（堆分配 vs 内联）",
        fontsize=10.2,
        pad=8,
    )
    ax2.set_xticks([i - 0.5 for i in range(1, len(PAYLOAD_ORDER))], minor=True)
    ax2.set_yticks([i - 0.5 for i in range(1, len(THRESHOLDS))], minor=True)
    ax2.grid(which="minor", color="#FFFFFF", linewidth=1.6)
    ax2.tick_params(which="minor", length=0)

    fig.suptitle(
        "手写 SmallVec 小缓冲优化实测：5 档内联阈值 × 6 档负载大小（GCC 13.3.0 -O2，7 轮均值）",
        fontsize=11.4,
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
