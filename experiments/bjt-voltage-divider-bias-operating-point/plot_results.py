#!/usr/bin/env python3
"""Plot BJT bias beta sweep and resistor-tolerance Q-point spread."""

from __future__ import annotations

import argparse
import csv
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"

BLUE = "#2C7BE5"
LIGHT_BLUE = "#7FA8F0"
DARK_BLUE = "#1B4F9C"
RED = "#D9534F"
GREEN = "#2E9E6B"
MUTED = "#5B6B8C"


def read_csv(name: str) -> list[dict[str, str]]:
    with (RESULTS / name).open(encoding="utf-8") as handle:
        return list(csv.DictReader(handle))


def setup() -> None:
    plt.rcParams["font.sans-serif"] = [
        "PingFang SC", "Hiragino Sans GB", "Arial Unicode MS", "DejaVu Sans",
    ]
    plt.rcParams["axes.unicode_minus"] = False
    plt.rcParams["font.size"] = 10


def plot_beta(output: Path) -> None:
    rows = read_csv("beta_sweep.csv")
    fig, (ax_ic, ax_vce) = plt.subplots(2, 1, figsize=(7.6, 6.6), sharex=True)

    for k, color, label in ((1.0, BLUE, "常规分压：R1=39 kΩ，R2=10 kΩ"),
                            (10.0, RED, "弱分压：R1=390 kΩ，R2=100 kΩ")):
        group = [r for r in rows if float(r["k"]) == k]
        bf = [int(r["bf"]) for r in group]
        ic = [float(r["ic_mA"]) for r in group]
        vce = [float(r["vce_V"]) for r in group]
        ax_ic.plot(bf, ic, "o-", ms=3.5, lw=1.8, color=color, label=label)
        ax_vce.plot(bf, vce, "o-", ms=3.5, lw=1.8, color=color, label=label)
        for target in (100, 300):
            r = next(r for r in group if int(r["bf"]) == target)
            ax_ic.scatter([target], [float(r["ic_mA"])], s=52, zorder=5,
                          facecolor="white", edgecolor=color, linewidth=1.8)
            ax_vce.scatter([target], [float(r["vce_V"])], s=52, zorder=5,
                           facecolor="white", edgecolor=color, linewidth=1.8)

    ax_ic.axhline(1.749, color=GREEN, ls="--", lw=1.3,
                  label="硬分压手算：Ic≈1.749 mA")
    ax_vce.axhline(6.753, color=GREEN, ls="--", lw=1.3,
                   label="硬分压手算：Vce≈6.753 V")
    ax_ic.set_ylabel("集电极电流 Ic（mA）")
    ax_vce.set_ylabel("集射极电压 Vce（V）")
    ax_vce.set_xlabel("模型正向电流增益 BF")
    ax_ic.set_title("β 增大时，弱分压电路的 Q 点明显上移", fontsize=14)
    ax_ic.grid(True, alpha=0.24)
    ax_vce.grid(True, alpha=0.24)
    ax_ic.set_xlim(45, 405)
    ax_ic.set_ylim(0.78, 1.83)
    ax_vce.set_ylim(6.55, 9.35)
    ax_ic.legend(loc="lower right", fontsize=8.5, framealpha=0.94)
    ax_vce.legend(loc="upper right", fontsize=8.5, framealpha=0.94)

    ax_ic.annotate("BF=100→300\nIc 仅 +5.3%", xy=(300, 1.676), xytext=(178, 1.18),
                   fontsize=9, color=DARK_BLUE,
                   arrowprops=dict(arrowstyle="->", color=DARK_BLUE, lw=1))
    ax_ic.annotate("Ic +38.1%", xy=(300, 1.386), xytext=(205, 1.04),
                   fontsize=9, color=RED,
                   arrowprops=dict(arrowstyle="->", color=RED, lw=1))
    fig.text(0.5, 0.012,
             "VCC=12 V，RC=2 kΩ，RE=1 kΩ；ngspice-47 教学 NPN 模型，27 °C；圆圈标出 BF=100/300。",
             ha="center", fontsize=8.5, color=MUTED)
    fig.tight_layout(rect=(0, 0.04, 1, 1))
    fig.savefig(output)
    plt.close(fig)
    print(f"Wrote {output}")


def plot_tolerance(output: Path) -> None:
    rows = read_csv("all_workpoints.csv")
    corners = [r for r in rows if r["case"].startswith("r1")]
    nominal = [r for r in rows if r["case"] == "nom"]

    fig, ax = plt.subplots(figsize=(7.6, 5.2))
    load_ic = [1.25, 2.05]
    ax.plot(load_ic, [12 - 3 * i for i in load_ic], "--", color=MUTED,
            lw=1.3, label="近似直流负载线：Vce≈12−3 kΩ×Ic")

    colors = {100: LIGHT_BLUE, 200: BLUE, 300: DARK_BLUE}
    for bf in (100, 200, 300):
        group = [r for r in corners if int(r["bf"]) == bf]
        ax.scatter([float(r["ic_mA"]) for r in group],
                   [float(r["vce_V"]) for r in group],
                   s=38, alpha=0.82, color=colors[bf], label=f"BF={bf}，16 个容差角点")
        n = next(r for r in nominal if int(r["bf"]) == bf)
        ax.scatter([float(n["ic_mA"])], [float(n["vce_V"])], s=115, marker="*",
                   color=colors[bf], edgecolor="white", linewidth=0.8, zorder=6)

    ax.set_xlim(1.30, 2.02)
    ax.set_ylim(5.75, 8.20)
    ax.set_xlabel("集电极电流 Ic（mA）")
    ax.set_ylabel("集射极电压 Vce（V）")
    ax.set_title("电阻 ±5% 与 β 一起把 Q 点铺成一个区域", fontsize=14)
    ax.grid(True, alpha=0.24)
    ax.legend(loc="upper right", fontsize=8.5, framealpha=0.94)
    ax.annotate("星号：标称电阻\nBF=200：1.654 mA / 7.029 V",
                xy=(1.6545, 7.0289), xytext=(1.36, 6.22), fontsize=9,
                color=DARK_BLUE,
                arrowprops=dict(arrowstyle="->", color=DARK_BLUE, lw=1))
    ax.text(1.315, 8.06, "全部点保持 Vbc<0，未进入饱和区", fontsize=9, color=GREEN)
    fig.text(0.5, 0.012,
             "R1、R2、RC、RE 各自独立取 ±5% 极值，共 16 组合；教学模型结果不是具体型号的批次保证。",
             ha="center", fontsize=8.5, color=MUTED)
    fig.tight_layout(rect=(0, 0.045, 1, 1))
    fig.savefig(output)
    plt.close(fig)
    print(f"Wrote {output}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output-dir", type=Path, default=RESULTS)
    args = parser.parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    setup()
    plot_beta(args.output_dir / "bjt-voltage-divider-bias-operating-point-beta-sweep.svg")
    plot_tolerance(args.output_dir / "bjt-voltage-divider-bias-operating-point-tolerance-q.svg")


if __name__ == "__main__":
    main()
