#!/usr/bin/env python3
"""Validate raw benchmark rounds, summarize them, and plot measured traversal cost."""

import argparse
import csv
import statistics
from collections import defaultdict
from pathlib import Path

import matplotlib.pyplot as plt

MODES = ("array", "heap", "pool", "shuffled")
LABELS = {
    "array": "数组（8 字节元素）",
    "heap": "独立 malloc 节点链表",
    "pool": "连续节点池链表",
    "shuffled": "乱序链接的独立节点",
}
COLORS = {
    "array": "#2C7BE5",
    "heap": "#E08A1E",
    "pool": "#2E9E6B",
    "shuffled": "#D9534F",
}


def read_raw(raw_dir):
    groups = defaultdict(list)
    paths = sorted(raw_dir.glob("*.csv"))
    if not paths:
        raise ValueError(f"no CSV files found in {raw_dir}")
    for path in paths:
        with path.open(newline="", encoding="utf-8") as handle:
            for row in csv.DictReader(handle):
                for key in ("n", "round", "repetitions", "elapsed_ns", "work_per_pass",
                            "requested_bytes", "usable_bytes", "rss_kib"):
                    row[key] = int(row[key])
                row["ns_per_element"] = float(row["ns_per_element"])
                groups[(row["mode"], row["n"])].append(row)
    for (mode, n), rows in groups.items():
        if mode not in MODES:
            raise ValueError(f"unknown mode {mode}")
        if len(rows) != 5:
            raise ValueError(f"{mode} n={n}: expected 5 rounds, got {len(rows)}")
        if len({row["repetitions"] for row in rows}) != 1:
            raise ValueError(f"{mode} n={n}: repetitions changed between rounds")
        if len({row["checksum"] for row in rows}) != 1:
            raise ValueError(f"{mode} n={n}: checksum changed between rounds")
        if any(row["checksum"] != row["expected_checksum"] for row in rows):
            raise ValueError(f"{mode} n={n}: unexpected checksum")
    return groups


def summarize(groups):
    rows = []
    for (mode, n), rounds in groups.items():
        values = sorted(row["ns_per_element"] for row in rounds)
        first = rounds[0]
        median = statistics.median(values)
        rows.append({
            "mode": mode,
            "n": n,
            "rounds": len(values),
            "repetitions": first["repetitions"],
            "min_ns_per_element": values[0],
            "median_ns_per_element": median,
            "max_ns_per_element": values[-1],
            "median_ms_per_pass": median * n / 1_000_000.0,
            "requested_bytes": first["requested_bytes"],
            "usable_bytes": first["usable_bytes"],
            "rss_kib": first["rss_kib"],
            "checksum": first["checksum"],
        })
    rows.sort(key=lambda row: (row["n"], MODES.index(row["mode"])))
    return rows


def ratios(summary):
    by_n = defaultdict(dict)
    for row in summary:
        by_n[row["n"]][row["mode"]] = row["median_ns_per_element"]
    output = []
    for n, values in sorted(by_n.items()):
        array = values["array"]
        heap = values["heap"]
        pool = values["pool"]
        shuffled = values["shuffled"]
        output.append({
            "n": n,
            "heap_over_array": heap / array,
            "pool_over_array": pool / array,
            "shuffled_over_array": shuffled / array,
            "heap_over_pool": heap / pool,
            "shuffled_over_heap": shuffled / heap,
        })
    return output


def write_csv(path, rows):
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def write_markdown(path, summary, ratio_rows):
    lines = [
        "# 自动汇总的实测结果",
        "",
        "每点 5 轮；下列耗时为 ns/元素的中位数，倍数也由中位数计算。",
        "",
        "| n | 数组 | 独立节点 | 节点池 | 乱序链接 | 独立/数组 | 节点池/数组 | 乱序/数组 |",
        "|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    by_n = defaultdict(dict)
    for row in summary:
        by_n[row["n"]][row["mode"]] = row
    for ratio in ratio_rows:
        n = ratio["n"]
        values = by_n[n]
        lines.append(
            f"| {n:,} | {values['array']['median_ns_per_element']:.3f} | "
            f"{values['heap']['median_ns_per_element']:.3f} | "
            f"{values['pool']['median_ns_per_element']:.3f} | "
            f"{values['shuffled']['median_ns_per_element']:.3f} | "
            f"{ratio['heap_over_array']:.2f}× | {ratio['pool_over_array']:.2f}× | "
            f"{ratio['shuffled_over_array']:.1f}× |"
        )
    max_n = max(row["n"] for row in summary)
    lines.extend([
        "",
        f"## n={max_n:,} 的内存字段",
        "",
        "RSS 是构建完成后的进程当前 RSS，包含运行时与分配器，不是纯数据字节，也不是峰值 RSS。",
        "",
        "| 结构 | 请求字节 | malloc_usable_size 字节 | 当前 RSS KiB |",
        "|---|---:|---:|---:|",
    ])
    for mode in MODES:
        row = by_n[max_n][mode]
        lines.append(f"| {LABELS[mode]} | {row['requested_bytes']:,} | "
                     f"{row['usable_bytes']:,} | {row['rss_kib']:,} |")
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def plot(summary, output):
    plt.rcParams["font.sans-serif"] = [
        "PingFang SC", "Hiragino Sans GB", "Noto Sans CJK SC", "sans-serif"
    ]
    plt.rcParams["axes.unicode_minus"] = False
    fig, axes = plt.subplots(1, 2, figsize=(11.2, 4.8))
    ns = sorted({row["n"] for row in summary})

    for mode in MODES:
        points = sorted((row for row in summary if row["mode"] == mode),
                        key=lambda row: row["n"])
        x = [row["n"] for row in points]
        median = [row["median_ns_per_element"] for row in points]
        lower = [row["median_ns_per_element"] - row["min_ns_per_element"] for row in points]
        upper = [row["max_ns_per_element"] - row["median_ns_per_element"] for row in points]
        axes[0].errorbar(x, median, yerr=[lower, upper], fmt="o-", markersize=4,
                         linewidth=1.6, capsize=3, color=COLORS[mode],
                         ecolor=COLORS[mode], alpha=0.9, label=LABELS[mode])
        total = [row["median_ms_per_pass"] for row in points]
        axes[1].plot(x, total, "o-", markersize=4, linewidth=1.6,
                     color=COLORS[mode], label=LABELS[mode])

    for ax in axes:
        ax.set_xscale("log")
        ax.set_xticks(ns)
        ax.set_xticklabels(["1 万", "10 万", "100 万", "1000 万"])
        ax.grid(True, which="both", alpha=0.22)
        ax.set_xlabel("逻辑元素数 n")
    axes[0].set_yscale("log")
    axes[0].set_ylabel("ns/元素（对数纵轴）")
    axes[0].set_title("归一化遍历成本")
    axes[1].set_yscale("log")
    axes[1].set_ylabel("ms/整趟（对数纵轴）")
    axes[1].set_title("单次完整遍历的中位耗时")
    handles, labels = axes[0].get_legend_handles_labels()
    fig.legend(handles, labels, loc="upper center", ncol=2, frameon=False,
               bbox_to_anchor=(0.5, 0.98), fontsize=9)
    fig.suptitle("数组与链表遍历：同一容器、GCC 13.3、-O2、每点 5 轮",
                 fontsize=12.5, y=1.03)
    fig.tight_layout(rect=(0, 0, 1, 0.88))
    output.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(output, bbox_inches="tight")
    plt.close(fig)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("raw_dir", type=Path)
    parser.add_argument("--results-dir", type=Path, default=Path("results"))
    parser.add_argument("--plot", type=Path, default=Path("results/traversal.svg"))
    args = parser.parse_args()

    summary = summarize(read_raw(args.raw_dir))
    ratio_rows = ratios(summary)
    args.results_dir.mkdir(parents=True, exist_ok=True)
    write_csv(args.results_dir / "summary.csv", summary)
    write_csv(args.results_dir / "ratios.csv", ratio_rows)
    write_markdown(args.results_dir / "summary.md", summary, ratio_rows)
    plot(summary, args.plot)

    for row in summary:
        print("SUMMARY mode={mode} n={n} rounds={rounds} "
              "repetitions={repetitions} min={min_ns_per_element:.6f} "
              "median={median_ns_per_element:.6f} max={max_ns_per_element:.6f} "
              "median_ms_per_pass={median_ms_per_pass:.6f} "
              "requested={requested_bytes} usable={usable_bytes} "
              "rss_kib={rss_kib}".format(**row))
    for row in ratio_rows:
        print("RATIO n={n} heap/array={heap_over_array:.4f} "
              "pool/array={pool_over_array:.4f} "
              "shuffled/array={shuffled_over_array:.4f} "
              "heap/pool={heap_over_pool:.4f} "
              "shuffled/heap={shuffled_over_heap:.4f}".format(**row))
    print(f"PLOT_WRITTEN {args.plot}")


if __name__ == "__main__":
    main()
