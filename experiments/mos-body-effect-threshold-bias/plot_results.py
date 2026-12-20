#!/usr/bin/env python3
"""Plot extracted Vth vs Vsb (with sqrt-law fit) and subthreshold swing vs Vsb.

Requires matplotlib. Reads results/metrics.csv and results/metrics.json
produced by run_experiments.py.
"""

from __future__ import annotations

import argparse
import csv
import json
import math
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

ROOT = Path(__file__).resolve().parent
BLUE = "#2C7BE5"
ORANGE = "#E08A1E"
GREEN = "#2E9E6B"
GRAY = "#5B6B8C"

plt.rcParams["font.sans-serif"] = ["PingFang SC", "Hiragino Sans GB", "sans-serif"]
plt.rcParams["axes.unicode_minus"] = False


def load_rows() -> list[dict]:
    with (ROOT / "results" / "metrics.csv").open() as fh:
        return list(csv.DictReader(fh))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", default=str(ROOT / "results" / "body-effect-threshold.svg"))
    args = parser.parse_args()

    rows = load_rows()
    metrics = json.loads((ROOT / "results" / "metrics.json").read_text())
    fit = metrics["body_law_fit_all"]
    vsb = [float(r["vsb_v"]) for r in rows]
    vth = [float(r["vth_v"]) for r in rows]
    swing = [float(r["s_mv_per_dec"]) for r in rows]

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(9.4, 3.9), gridspec_kw={"wspace": 0.30})

    grid = [i * 0.01 for i in range(0, 101)]
    fitted = [
        fit["vth0_v"] + fit["gamma_v_sqrt_v"] * (math.sqrt(fit["two_phi_f_v"] + v) - math.sqrt(fit["two_phi_f_v"]))
        for v in grid
    ]
    ax1.plot(grid, fitted, color=BLUE, lw=1.8, label="sqrt 拟合曲线")
    ax1.plot(vsb, vth, color=ORANGE, ls="none", marker="o", ms=6, label="实测 Vth（恒流 1 µA）")
    for idx, (v, t) in enumerate(zip(vsb, vth)):
        dx, dy, ha = (8, -15, "left") if idx == 0 else (0, 8, "center")
        if idx == len(vsb) - 1:
            dx, dy, ha = (-8, 8, "right")
        ax1.annotate(f"{t:.3f}", xy=(v, t), xytext=(dx, dy), textcoords="offset points",
                     ha=ha, fontsize=7.8, color=ORANGE)
    ax1.text(
        0.04,
        0.95,
        f"拟合：Vt0={fit['vth0_v']:.3f} V, γ={fit['gamma_v_sqrt_v']:.3f} V$^{{1/2}}$\n"
        f"2φF={fit['two_phi_f_v']:.3f} V, RMSE={fit['rmse_mv']:.2f} mV",
        transform=ax1.transAxes,
        va="top",
        fontsize=8.2,
        color=GRAY,
    )
    ax1.set_xlim(-0.03, 1.03)
    ax1.set_ylim(0.50, 0.78)
    ax1.set_xlabel("源-衬反偏电压 $V_{SB}$ (V)")
    ax1.set_ylabel("阈值电压 $V_{TH}$ (V)")
    ax1.set_title("(a) 阈值随体偏升高，且上升趋缓", fontsize=10.5)
    ax1.grid(True, ls=":", lw=0.6, color="#CBD5E1")
    ax1.legend(loc="lower right", fontsize=8, frameon=False)

    ax2.plot(vsb, swing, color=BLUE, marker="o", ms=6, lw=1.7)
    for idx, (v, s) in enumerate(zip(vsb, swing)):
        dx, dy, ha = (8, -15, "left") if idx == 0 else (0, 8, "center")
        if idx == len(vsb) - 1:
            dx, dy, ha = (-8, 8, "right")
        ax2.annotate(f"{s:.1f}", xy=(v, s), xytext=(dx, dy), textcoords="offset points",
                     ha=ha, fontsize=8, color=BLUE)
    ax2.axhline(metrics["ideal_floor_mv_per_dec"], color=GRAY, ls=":", lw=1.2)
    ax2.text(0.2, metrics["ideal_floor_mv_per_dec"] + 0.6,
             f"热力学下限 {metrics['ideal_floor_mv_per_dec']:.1f} mV/dec", fontsize=8, color=GRAY)
    ax2.set_xlim(-0.03, 1.03)
    ax2.set_ylim(55, 95)
    ax2.set_xlabel("源-衬反偏电压 $V_{SB}$ (V)")
    ax2.set_ylabel("亚阈值摆幅 S (mV/dec)")
    ax2.set_title("(b) 反偏加深时 S 略降（耗尽电容变小）", fontsize=10.5)
    ax2.grid(True, ls=":", lw=0.6, color="#CBD5E1")

    fig.subplots_adjust(left=0.075, right=0.985, top=0.91, bottom=0.19)
    out = Path(args.output)
    out.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(out, format="svg")
    print(f"Wrote {out}")


if __name__ == "__main__":
    main()
