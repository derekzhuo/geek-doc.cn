#!/usr/bin/env python3
"""Plot R(T), closed-loop current and fixed-current delta-Vgs from result CSVs."""

from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

BLUE = "#2C7BE5"
GREEN = "#2E9E6B"
ORANGE = "#E08A1E"
PURPLE = "#7A5BD4"
GRAY = "#5B6B8C"
GRID = "#CBD5E1"

plt.rcParams["font.sans-serif"] = [
    "PingFang SC", "Hiragino Sans GB", "Noto Sans CJK SC", "sans-serif"
]
plt.rcParams["axes.unicode_minus"] = False

DETAIL_TEMPS = (-40, 0, 27, 85, 125)


def read_csv(results_dir: Path, name: str) -> list[dict[str, str]]:
    with (results_dir / name).open(newline="") as handle:
        return list(csv.DictReader(handle))


def style_axis(ax) -> None:
    ax.grid(True, ls=":", lw=0.6, color=GRID, zorder=0)
    ax.set_axisbelow(True)
    ax.spines[["top", "right"]].set_visible(False)


def grouped(rows: list[dict[str, str]], variant: str) -> dict[float, dict[str, str]]:
    return {
        float(row["temp_c"]): row
        for row in rows
        if row["variant"] == variant
    }


def plot_resistor(results_dir: Path, output_dir: Path) -> None:
    rows = read_csv(results_dir, "resistor-r-t.csv")
    full = grouped(rows, "full_tc")
    zero = grouped(rows, "zero_tc")
    fig, ax = plt.subplots(figsize=(7.2, 4.65))
    fig.subplots_adjust(bottom=0.22)
    style_axis(ax)

    for data, color, label in (
        (full, BLUE, "完整模型：保留 rbody 温度项"),
        (zero, GREEN, "零温对照：仅 rbody tc1/tc2 置零"),
    ):
        temps = sorted(data)
        ax.plot(
            temps,
            [float(data[t]["resistance_ohm"]) / 1000 for t in temps],
            color=color,
            lw=1.9,
            label=label,
            zorder=3,
        )
        ax.scatter(
            DETAIL_TEMPS,
            [float(data[t]["resistance_ohm"]) / 1000 for t in DETAIL_TEMPS],
            s=28,
            color=color,
            edgecolor="white",
            linewidth=0.8,
            zorder=4,
        )

    r27 = float(full[27]["resistance_ohm"]) / 1000
    ax.axvline(27, color=GRAY, lw=0.8, ls=":", zorder=1)
    ax.annotate(
        f"27 °C：{r27:.3f} kΩ",
        xy=(27, r27),
        xytext=(38, 17),
        textcoords="offset points",
        fontsize=8.6,
        color=GRAY,
        arrowprops={"arrowstyle": "-", "color": GRAY, "lw": 0.7},
    )
    ax.annotate(
        f"−40 °C：{float(full[-40]['resistance_ohm']) / 1000:.3f} kΩ",
        xy=(-40, float(full[-40]["resistance_ohm"]) / 1000),
        xytext=(10, 5),
        textcoords="offset points",
        fontsize=8.3,
        color=BLUE,
    )
    ax.annotate(
        f"125 °C：{float(full[125]['resistance_ohm']) / 1000:.3f} kΩ",
        xy=(125, float(full[125]["resistance_ohm"]) / 1000),
        xytext=(-105, -22),
        textcoords="offset points",
        fontsize=8.3,
        color=BLUE,
    )

    ax.set_xlim(-45, 130)
    ax.set_ylim(10.35, 13.42)
    ax.set_xticks([-40, 0, 27, 85, 125])
    ax.set_xlabel("温度 (°C)")
    ax.set_ylabel("二端电阻 $R$ (kΩ)")
    ax.set_title("固定 0.100 V 偏置时直接测得的电阻温度曲线", fontsize=11)
    ax.legend(loc="upper right", fontsize=8.5, frameon=False)
    fig.text(
        0.5,
        0.012,
        "条件：Sky130 xhigh_po_0p35，W=0.35 µm、L=2 µm，单只；TT、typical r+c，tnom=27 °C。\n"
        "阻值由 R=V/|I| 计算，圆点为正文列出的五个温度点。",
        ha="center",
        fontsize=7.5,
        color=GRAY,
        linespacing=1.5,
    )
    fig.savefig(output_dir / "bias-resistor-tempco-r-t.svg", format="svg",
                bbox_inches="tight", pad_inches=0.16)
    plt.close(fig)


def plot_loop(results_dir: Path, output_dir: Path) -> None:
    rows = read_csv(results_dir, "loop-i-t.csv")
    vgs_rows = read_csv(results_dir, "fixed-current-vgs.csv")
    summary = json.loads((results_dir / "summary.json").read_text())
    full = grouped(rows, "full_tc")
    zero = grouped(rows, "zero_tc")

    fig, (ax1, ax2) = plt.subplots(
        2, 1, figsize=(7.2, 7.35), gridspec_kw={"hspace": 0.43}
    )
    fig.subplots_adjust(bottom=0.13)
    for ax in (ax1, ax2):
        style_axis(ax)

    for data, color, label in (
        (full, BLUE, "完整电阻模型"),
        (zero, GREEN, "零温电阻对照"),
    ):
        temps = sorted(data)
        ax1.plot(
            temps,
            [float(data[t]["i_right_uA"]) for t in temps],
            color=color,
            lw=1.9,
            label=label,
            zorder=3,
        )
        ax1.scatter(
            DETAIL_TEMPS,
            [float(data[t]["i_right_uA"]) for t in DETAIL_TEMPS],
            s=28,
            color=color,
            edgecolor="white",
            linewidth=0.8,
            zorder=4,
        )

    i27 = summary["metrics"]["full_tc"]["i27_uA"]
    ax1.axvline(27, color=GRAY, lw=0.8, ls=":", zorder=1)
    ax1.annotate(
        f"两组在 27 °C 均为 {i27:.3f} µA",
        xy=(27, i27),
        xytext=(36, -28),
        textcoords="offset points",
        fontsize=8.4,
        color=GRAY,
        arrowprops={"arrowstyle": "-", "color": GRAY, "lw": 0.7},
    )
    ax1.set_xlim(-45, 130)
    ax1.set_xticks([-40, 0, 27, 85, 125])
    ax1.set_xlabel("温度 (°C)")
    ax1.set_ylabel("右支路电流 $I_{right}$ (µA)")
    ax1.set_title("(a) 同一自偏置环路中的电流温度特性", fontsize=10.8)
    ax1.legend(loc="upper left", fontsize=8.6, frameon=False)

    temps = [float(row["temp_c"]) for row in vgs_rows]
    delta_mv = [float(row["delta_vgs_v"]) * 1000 for row in vgs_rows]
    ax2.plot(temps, delta_mv, color=PURPLE, lw=1.9, marker="o", ms=4.5,
             mfc="white", mew=1.3, zorder=3)
    for temp, value in zip(temps, delta_mv):
        ax2.annotate(
            f"{value:.1f}",
            xy=(temp, value),
            xytext=(0, 8),
            textcoords="offset points",
            ha="center",
            fontsize=7.8,
            color=PURPLE,
        )
    fixed = summary["fixed_current_vgs"]
    ax2.set_xlim(-50, 135)
    ax2.set_xticks(DETAIL_TEMPS)
    ax2.set_xlabel("温度 (°C)")
    ax2.set_ylabel("$V_{GS4}-V_{GS16}$ (mV)")
    ax2.set_title("(b) 固定电流与源极偏置下，两只 NMOS 的栅源电压差", fontsize=10.8)
    ax2.text(
        0.02,
        0.96,
        f"$I_D$={fixed['current_uA']:.3f} µA；$V_{{S16}}$={fixed['vs16_v']*1000:.1f} mV（固定）",
        transform=ax2.transAxes,
        va="top",
        fontsize=8.3,
        color=GRAY,
    )
    fig.text(
        0.5,
        0.012,
        "条件：VDD=1.8 V，TT；PMOS 20/1，NMOS 4/2 与 16/2，电阻 0.35 µm/2 µm。\n"
        "（a）为 1 °C 直流扫描；（b）为独立固定电流诊断，不代表环路中逐点变化的 Vs。",
        ha="center",
        fontsize=7.5,
        color=GRAY,
        linespacing=1.5,
    )
    fig.savefig(output_dir / "bias-resistor-tempco-current-vgs.svg", format="svg",
                bbox_inches="tight", pad_inches=0.16)
    plt.close(fig)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--results-dir", type=Path, default=Path(__file__).resolve().parent / "results")
    parser.add_argument("--output-dir", type=Path, default=Path(__file__).resolve().parent / "figures")
    args = parser.parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    plot_resistor(args.results_dir, args.output_dir)
    plot_loop(args.results_dir, args.output_dir)
    print(f"Wrote SVGs to {args.output_dir}")


if __name__ == "__main__":
    main()
