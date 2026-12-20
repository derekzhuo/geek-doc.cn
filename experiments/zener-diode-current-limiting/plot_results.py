#!/usr/bin/env python3
"""Plot zener shunt regulator sweeps from results/ CSV files (matplotlib)."""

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
GREEN = "#2E9E6E"
PALE_GREEN = "#E8F6EF"
MUTED = "#5B6B8C"

UNIT_COLORS = {"low": LIGHT_BLUE, "nom": BLUE, "high": DARK_BLUE}
UNIT_LABELS = {"low": "Vz 下限 4.8 V", "nom": "Vz 标称 5.1 V", "high": "Vz 上限 5.4 V"}


def read_csv(name: str) -> list[dict[str, str]]:
    with (RESULTS / name).open(encoding="utf-8") as handle:
        return list(csv.DictReader(handle))


def setup_style() -> None:
    plt.rcParams["font.sans-serif"] = [
        "PingFang SC",
        "Hiragino Sans GB",
        "Arial Unicode MS",
        "DejaVu Sans",
    ]
    plt.rcParams["axes.unicode_minus"] = False
    plt.rcParams["svg.fonttype"] = "path"


def plot_window(output: Path) -> None:
    rows = read_csv("rs_sweep.csv")
    fig, (ax_reg, ax_pwr) = plt.subplots(2, 1, figsize=(8.6, 7.0), sharex=True)

    for ax in (ax_reg, ax_pwr):
        ax.axvspan(84.2, 216.0, color=PALE_GREEN, zorder=0)
        ax.axvline(84.2, color=MUTED, ls="--", lw=0.9)
        ax.axvline(216.0, color=MUTED, ls="--", lw=0.9)
        ax.axvline(150.0, color="#1F2937", ls=":", lw=1.6)
        ax.grid(True, alpha=0.25)
        ax.set_xlim(60, 300)

    for unit in ("low", "nom", "high"):
        reg = [r for r in rows if r["unit"] == unit and r["corner"] == "reg"]
        ax_reg.plot(
            [float(r["rs_Ohm"]) for r in reg],
            [float(r["iz_mA"]) for r in reg],
            color=UNIT_COLORS[unit], lw=2.0, label=UNIT_LABELS[unit],
        )
        pwr = [r for r in rows if r["unit"] == unit and r["corner"] == "pwr"]
        ax_pwr.plot(
            [float(r["rs_Ohm"]) for r in pwr],
            [float(r["pz_mW"]) for r in pwr],
            color=UNIT_COLORS[unit], lw=2.0, label=UNIT_LABELS[unit],
        )

    ax_reg.axhline(5.0, color=RED, ls="--", lw=1.2)
    ax_reg.text(89, 6.2, "最低稳压电流 IZT = 5 mA", color=RED, fontsize=9)
    ax_reg.set_ylim(0, 80)
    ax_reg.set_ylabel("稳压管电流 Iz（mA）\n10.8 V 输入、20 mA 负载")
    ax_reg.set_title("限流电阻的合法窗口：Rs 扫描下的稳压边界与功耗边界", fontsize=14)
    ax_reg.text(219, 68, "上边界", fontsize=9, color=MUTED)
    ax_reg.annotate("150 Ω：Iz≈16.5 mA", xy=(150, 16.5), xytext=(168, 36),
                    fontsize=9, color="#1F2937",
                    arrowprops=dict(arrowstyle="->", color="#1F2937", lw=1.0))
    ax_reg.legend(loc="upper right", fontsize=8.5, framealpha=0.92)

    ax_pwr.axhline(500.0, color=RED, ls="--", lw=1.2)
    ax_pwr.text(96, 545, "最大功耗 Pmax = 500 mW", color=RED, fontsize=9)
    ax_pwr.set_ylim(0, 800)
    ax_pwr.set_ylabel("稳压管功耗 Pz（mW）\n13.2 V 输入、负载开路")
    ax_pwr.set_xlabel("限流电阻 Rs（Ω）")
    ax_pwr.annotate("150 Ω：Pz≈284 mW", xy=(150, 284), xytext=(166, 470),
                    fontsize=9, color="#1F2937",
                    arrowprops=dict(arrowstyle="->", color="#1F2937", lw=1.0))
    ax_pwr.text(96, 735, "保守窗口 84.2～216 Ω", fontsize=9, color=GREEN)
    ax_pwr.text(63, 755, "下边界", fontsize=9, color=MUTED)
    ax_pwr.text(219, 700, "上边界", fontsize=9, color=MUTED)

    fig.text(
        0.5, 0.015,
        "ngspice-47 教学模型：Vz(5 mA)=5.1 V、Zzt(5 mA)≈35 Ω，27 °C；不含温升与热漂移。",
        ha="center", fontsize=8.5, color=MUTED,
    )
    fig.tight_layout(rect=(0, 0.04, 1, 1))
    fig.savefig(output)
    plt.close(fig)
    print(f"Wrote {output}")


def plot_regulation(output: Path) -> None:
    load = read_csv("regulation_load.csv")
    line = read_csv("regulation_line.csv")
    fig, (ax_load, ax_line) = plt.subplots(2, 1, figsize=(8.6, 6.8))

    vin_colors = {10.8: LIGHT_BLUE, 12.0: BLUE, 13.2: DARK_BLUE}
    for vin in (10.8, 12.0, 13.2):
        sub = [r for r in load if abs(float(r["vin_V"]) - vin) < 1e-6]
        ax_load.plot(
            [float(r["il_mA"]) for r in sub],
            [float(r["vz_V"]) for r in sub],
            color=vin_colors[vin], lw=2.0, label=f"Vin = {vin:.1f} V",
        )
    ax_load.set_xlim(0, 20)
    ax_load.set_ylim(5.30, 5.70)
    ax_load.set_xticks(range(0, 21, 2))
    ax_load.set_ylabel("稳压节点电压 Vz（V）")
    ax_load.set_xlabel("负载电流 IL（mA）")
    ax_load.set_title("输出不是钉死在 5.1 V：负载与输入变化各带来百毫伏级偏移", fontsize=14)
    ax_load.grid(True, alpha=0.25)
    ax_load.legend(loc="upper right", fontsize=8.5, framealpha=0.92)
    ax_load.annotate("12 V：ΔVz≈166 mV", xy=(20, 5.418), xytext=(10.2, 5.345),
                     fontsize=9, color="#1F2937",
                     arrowprops=dict(arrowstyle="->", color="#1F2937", lw=1.0))

    line_colors = {0.0: BLUE, 20.0: RED}
    for il in (0.0, 20.0):
        sub = [r for r in line if abs(float(r["il_mA"]) - il) < 1e-6]
        ax_line.plot(
            [float(r["vin_V"]) for r in sub],
            [float(r["vz_V"]) for r in sub],
            color=line_colors[il], lw=2.0,
            label="负载开路（IL=0）" if il == 0.0 else "满载（IL=20 mA）",
        )
    ax_line.set_xlim(10.8, 13.2)
    ax_line.set_ylim(5.30, 5.70)
    ax_line.set_xticks([10.8, 11.4, 12.0, 12.6, 13.2])
    ax_line.set_ylabel("稳压节点电压 Vz（V）")
    ax_line.set_xlabel("输入电压 Vin（V）")
    ax_line.grid(True, alpha=0.25)
    ax_line.legend(loc="upper left", fontsize=8.5, framealpha=0.92)
    ax_line.annotate("满载 10.8→13.2 V：ΔVz≈160 mV", xy=(13.2, 5.491), xytext=(11.15, 5.425),
                     fontsize=9, color="#1F2937",
                     arrowprops=dict(arrowstyle="->", color="#1F2937", lw=1.0))

    fig.text(
        0.5, 0.015,
        "Rs=150 Ω，标称 Vz 单元，ngspice-47 教学模型；手册 Zzt 上限折算的负载波动保守上限约 568 mV。",
        ha="center", fontsize=8.5, color=MUTED,
    )
    fig.tight_layout(rect=(0, 0.04, 1, 1))
    fig.savefig(output)
    plt.close(fig)
    print(f"Wrote {output}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--output-dir", type=Path, default=RESULTS,
        help="directory for output SVGs (default: results/)",
    )
    args = parser.parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    setup_style()
    plot_window(args.output_dir / "zener-diode-current-limiting-window.svg")
    plot_regulation(args.output_dir / "zener-diode-current-limiting-regulation.svg")


if __name__ == "__main__":
    main()
