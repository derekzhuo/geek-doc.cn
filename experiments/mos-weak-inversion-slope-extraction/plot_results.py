#!/usr/bin/env python3
"""Plot the measured weak-inversion curve and one-decade local swing.

Requires matplotlib. Reads results/vgs_sweep.dat and results/metrics.json
produced by run_experiments.py.
"""

from __future__ import annotations

import argparse
import json
import math
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

ROOT = Path(__file__).resolve().parent
BLUE = "#2C7BE5"
LIGHT = "#EEF6FF"
ORANGE = "#E08A1E"
GREEN = "#2E9E6B"
RED = "#D9534F"
GRAY = "#5B6B8C"

plt.rcParams["font.sans-serif"] = ["PingFang SC", "Hiragino Sans GB", "sans-serif"]
plt.rcParams["axes.unicode_minus"] = False


def load_sweep() -> tuple[list[float], list[float]]:
    vgs: list[float] = []
    ids: list[float] = []
    for line in (ROOT / "results" / "vgs_sweep.dat").read_text().splitlines():
        parts = line.split()
        if len(parts) >= 2:
            vgs.append(float(parts[0]))
            ids.append(abs(float(parts[1])))
    return vgs, ids


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", default=str(ROOT / "results" / "weak-inversion-slope.svg"))
    args = parser.parse_args()

    vgs, ids = load_sweep()
    metrics = json.loads((ROOT / "results" / "metrics.json").read_text())
    windows = {w["window"]: w for w in metrics["windows"]}
    sliding = metrics["sliding_decades"]

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(9.4, 3.9), gridspec_kw={"wspace": 0.32})

    log_ids = [math.log10(i) for i in ids]
    ax1.plot(vgs, log_ids, color=BLUE, lw=1.8, label="实测 $\\log_{10} I_D$")
    for name, color, vmin, vmax, dx, dy, ha in [
        ("A", GREEN, 0.05, 0.30, 6, -14, "left"),
        ("C", ORANGE, 0.25, 0.47, -6, 10, "right"),
        ("E", RED, 0.42, 0.68, -8, 10, "right"),
    ]:
        w = windows[name]
        xs = [vmin, vmax]
        ys = [w["slope_dec_per_v"] * v + w["intercept_log10_a"] for v in xs]
        ax1.plot(xs, ys, color=color, lw=1.6, ls="--")
        ax1.annotate(
            f"{name}: {w['s_mv_per_dec']:.1f} mV/dec",
            xy=(vmax, ys[-1]),
            xytext=(dx, dy),
            textcoords="offset points",
            ha=ha,
            color=color,
            fontsize=8.5,
        )
    ax1.axvspan(0.099, 0.354, color=LIGHT, zorder=0)
    ax1.set_xlim(0.0, 0.9)
    ax1.set_ylim(-12.6, -4.0)
    ax1.set_xlabel("栅源电压 $V_{GS}$ (V)")
    ax1.set_ylabel("$\\log_{10}(I_D / \\mathrm{A})$")
    ax1.set_title("(a) 半对数转移特性与三段拟合", fontsize=10.5)
    ax1.grid(True, ls=":", lw=0.6, color="#CBD5E1")
    ax1.legend(loc="lower right", fontsize=8, frameon=False)

    xs = [s["decade_center_log10_a"] for s in sliding]
    ys = [s["s_mv_per_dec"] for s in sliding]
    ax2.plot(xs, ys, color=BLUE, marker="o", ms=5, lw=1.6)
    for x, y in zip(xs, ys):
        ax2.annotate(f"{y:.1f}", xy=(x, y), xytext=(0, 7), textcoords="offset points",
                     ha="center", fontsize=8, color=BLUE)
    floor = metrics["ideal_floor_mv_per_dec"]
    ax2.axhline(floor, color=GRAY, ls=":", lw=1.3)
    ax2.text(-11.35, floor + 2.2,
             f"热力学下限 {floor:.1f} mV/dec (n=1)",
             fontsize=8, color=GRAY)
    ax2.set_xlim(-11.5, -4.6)
    ax2.set_ylim(53, 124)
    ax2.set_xlabel("$\\log_{10}(I_D / \\mathrm{A})$（1 个数量级窗口中心）")
    ax2.set_ylabel("局部亚阈值摆幅 S (mV/dec)")
    ax2.set_title("(b) 逐数量级窗口的局部 S", fontsize=10.5)
    ax2.grid(True, ls=":", lw=0.6, color="#CBD5E1")

    fig.subplots_adjust(left=0.075, right=0.985, top=0.91, bottom=0.19)
    out = Path(args.output)
    out.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(out, format="svg")
    print(f"Wrote {out}")


if __name__ == "__main__":
    main()
