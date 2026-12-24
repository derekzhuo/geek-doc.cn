#!/usr/bin/env python3
"""站点配图：从 SRAM 6T 实测 CSV 生成两张 SVG 数据图（主站 public/diagrams/sram-6t-*.svg）。

用法：python3 make_site_charts.py [--results results] [--out figures]
依赖：matplotlib（本机用 /tmp/chartenv/bin/python）。
"""
from __future__ import annotations

import argparse
import csv
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.ticker import NullFormatter  # noqa: E402

BLUE = "#2C7BE5"
GREEN = "#2E9E6B"
RED = "#D9534F"
AMBER = "#E08A1E"
GRAY = "#526071"
GRID = "#CBD5E1"

plt.rcParams["font.sans-serif"] = ["Hiragino Sans GB", "PingFang SC", "Heiti SC", "Noto Sans CJK SC", "sans-serif"]
plt.rcParams["axes.unicode_minus"] = False
plt.rcParams["font.size"] = 12.5


def read_csv(path: Path):
    with path.open(newline="") as fh:
        return list(csv.DictReader(fh))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--results", default=str(Path(__file__).resolve().parent / "results"))
    ap.add_argument("--out", default=str(Path(__file__).resolve().parent / "figures"))
    args = ap.parse_args()
    results = Path(args.results)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    read_rows = read_csv(results / "read_sweep.csv")
    write_rows = read_csv(results / "write_sweep.csv")
    trip_rows = read_csv(results / "trip_points.csv")
    vm = next(float(r["vm_v"]) for r in trip_rows if abs(float(r["wp"]) - 1.0) < 1e-9)

    # ---- 读扫描：V_Q,max 与 ΔV_BL vs CR ----
    rs = sorted(read_rows, key=lambda r: float(r["cr"]))
    cr = [float(r["cr"]) for r in rs]
    vq = [float(r["vq_max_v"]) for r in rs]
    dbl = [float(r["delta_bl_v"]) for r in rs]
    flipped = [r["flipped"].strip().lower() == "true" for r in rs]
    ok = [(x, y) for x, y, f in zip(cr, vq, flipped) if not f]
    bad = [(x, y) for x, y, f in zip(cr, vq, flipped) if f]

    fig, ax = plt.subplots(figsize=(9.6, 5.8), dpi=120)
    ax.set_xscale("log")
    ax.axvspan(0.15, 0.22, color=RED, alpha=0.10)
    ax.axhline(vm, color=RED, linestyle="--", linewidth=1.8, label=f"反相器翻转阈值 VM = {vm:.4f} V")
    ax.plot([p[0] for p in ok], [p[1] for p in ok], marker="o", color=BLUE, linewidth=2.4,
            label="存储 0 节点读扰动峰值 V_Q,max（未失守）")
    if bad:
        ax.plot([p[0] for p in bad], [p[1] for p in bad], marker="X", markersize=11, color=RED,
                linestyle="none", label="读出失守（末态两节点都停在 0.524 V）")
    ax.plot(cr, dbl, marker="s", color=GREEN, linewidth=2.4, label="位线小摆幅 ΔV_BL")

    for x, y, f in zip(cr, vq, flipped):
        if x == 0.2:
            ax.annotate(f"{y:.3f} V", (x, y), textcoords="offset points", xytext=(8, 4), fontsize=10.5, color=RED)
        elif x == 0.25:
            ax.annotate(f"{y:.3f} V", (x, y), textcoords="offset points", xytext=(6, 8), fontsize=10.5, color=BLUE)
        elif x == 1.0:
            ax.annotate(f"{y:.3f} V", (x, y), textcoords="offset points", xytext=(6, 8), fontsize=10.5, color=BLUE)
        elif x == 2.0:
            ax.annotate(f"{y:.3f} V", (x, y), textcoords="offset points", xytext=(-12, -18), fontsize=10.5, color=BLUE)
        elif x == 4.0:
            ax.annotate(f"{y:.3f} V", (x, y), textcoords="offset points", xytext=(6, -16), fontsize=10.5, color=BLUE)
    for x, y in zip(cr, dbl):
        if x == 0.25:
            ax.annotate(f"{y:.3f} V", (x, y), textcoords="offset points", xytext=(6, -16), fontsize=10.5, color=GREEN)
        elif x == 2.0:
            ax.annotate(f"{y:.3f} V", (x, y), textcoords="offset points", xytext=(0, 10), fontsize=10.5, color=GREEN)
        elif x == 4.0:
            ax.annotate(f"{y:.3f} V", (x, y), textcoords="offset points", xytext=(6, 6), fontsize=10.5, color=GREEN)

    ax.set_xlabel("单元比 CR = (W/L)_下拉 / (W/L)_访问（Wd=2 μm，改变 Wa）")
    ax.set_ylabel("电压 (V)")
    ax.set_title("读扫描：CR 越大，存储 0 节点被抬得越低，位线小摆幅也越小", pad=12)
    ax.set_xticks([0.17, 0.25, 0.5, 1.0, 2.0, 4.0])
    ax.set_xticklabels(["0.17", "0.25", "0.5", "1.0", "2.0", "4.0"])
    ax.xaxis.set_minor_formatter(NullFormatter())
    ax.set_xlim(0.15, 6.6)
    ax.grid(True, which="both", color=GRID, linewidth=0.8, alpha=0.7)
    ax.set_ylim(0, 0.74)
    ax.text(0.30, 0.605, "← CR ≤ 0.20 失守区", color=RED, fontsize=10.5, ha="left", va="center")
    ax.text(0.42, vm + 0.028, f"CR=2.0 余量 {vm - 0.1516:.3f} V", color=GRAY, fontsize=10.5)
    ax.legend(loc="upper right", fontsize=10.2, framealpha=0.95)
    fig.tight_layout()
    fig.savefig(out / "sram-6t-read-disturb.svg")
    plt.close(fig)

    # ---- 写 0 扫描：t_flip 与失守区 vs PR ----
    ws = sorted(write_rows, key=lambda r: float(r["pr"]))
    prs = [float(r["pr"]) for r in ws]
    succ = [r["success"].strip().lower() == "true" for r in ws]
    tf = [float(r["t_flip_ns"]) * 1000 if r["t_flip_ns"] not in ("", "None") else None for r in ws]
    idx_ok = [i for i, (s, t) in enumerate(zip(succ, tf)) if s and t is not None]
    idx_fail = [i for i, (s, t) in enumerate(zip(succ, tf)) if not (s and t is not None)]

    fig, ax = plt.subplots(figsize=(9.6, 5.6), dpi=120)
    if idx_fail:
        ax.axvspan(min(idx_fail) - 0.5, max(idx_fail) + 0.5, color=RED, alpha=0.10)
    for i in idx_ok:
        ax.bar(i, tf[i], width=0.62, color=BLUE, alpha=0.9)
        ax.text(i, tf[i] + 1.4, f"{tf[i]:.0f} ps" if abs(tf[i] - round(tf[i])) < 0.2 else f"{tf[i]:.1f} ps",
                ha="center", va="bottom", fontsize=10.5, color=BLUE)
    for i in idx_fail:
        ax.plot([i], [2.0], marker="X", markersize=12, color=RED)
    if idx_fail:
        mid = (min(idx_fail) + max(idx_fail)) / 2
        ax.text(mid, 6.0, "写不进（Q 维持 1.2 V）", ha="center", va="bottom", fontsize=11.5, color=RED)
    ax.set_xticks(list(range(len(ws))))
    ax.set_xticklabels([f"{p:g}" for p in prs])
    ax.set_xlabel("上拉比 PR = (W/L)_PMOS上拉 / (W/L)_访问（Wd=2 μm，Wa=1 μm，改变 Wp）")
    ax.set_ylabel("翻转时间 t_flip (ps)")
    ax.set_title("写 0 扫描：PR ≤ 6 能在 35~50 ps 内翻转，PR ≥ 10 上拉压过访问管", pad=12)
    ax.set_ylim(0, 62)
    ax.grid(True, axis="y", color=GRID, linewidth=0.8, alpha=0.7)
    fig.tight_layout()
    fig.savefig(out / "sram-6t-write-flip.svg")
    plt.close(fig)

    print("wrote", out / "sram-6t-read-disturb.svg", out / "sram-6t-write-flip.svg")


if __name__ == "__main__":
    main()
