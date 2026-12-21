#!/usr/bin/env python3
"""Plot measured ngspice startup trajectories as a two-panel SVG."""

import argparse
import json
from pathlib import Path

import matplotlib.pyplot as plt
from matplotlib.ticker import FuncFormatter

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"

BLUE = "#2C7BE5"
PURPLE = "#7A5BD4"
ORANGE = "#E08A1E"
INK = "#25304A"
MUTED = "#667085"
GRID = "#E6EAF0"

plt.rcParams.update({
    "font.sans-serif": ["PingFang SC", "Hiragino Sans GB", "Noto Sans CJK SC", "sans-serif"],
    "axes.unicode_minus": False,
    "font.size": 10,
    "axes.titlesize": 11,
    "axes.labelsize": 10,
    "legend.fontsize": 9,
    "text.color": INK,
    "axes.labelcolor": INK,
    "xtick.color": MUTED,
    "ytick.color": MUTED,
    "axes.edgecolor": "#C8D0DC",
})


def read_waveform(tag):
    rows = []
    lines = (RESULTS / "data" / f"{tag}.dat").read_text().splitlines()
    for line in lines:
        values = [float(value) for value in line.split()]
        if len(values) != 16:
            continue
        rows.append({
            "t": values[0],
            "vdd": values[1],
            "n": values[3],
            "st": values[9],
            "iright": values[13],
        })
    return rows


def style_axis(axis):
    axis.spines["top"].set_visible(False)
    axis.spines["right"].set_visible(False)
    axis.grid(axis="y", color=GRID, linewidth=0.8)
    axis.set_axisbelow(True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", default="startup-trajectories.svg")
    args = parser.parse_args()
    summary = json.loads((RESULTS / "summary.json").read_text())
    cases = {case["tag"]: case for case in summary["cases"]}

    fig, (top, bottom) = plt.subplots(2, 1, figsize=(7.2, 7.4), constrained_layout=True)

    fast_on = read_waveform("ramp_fast_p27c_on")
    fast_off = read_waveform("ramp_fast_p27c_off")
    for rows, label, color, linestyle in (
        (fast_on, "启动管开启", BLUE, "-"),
        (fast_off, "启动管关断", PURPLE, "--"),
    ):
        selected = [row for row in rows if row["t"] <= 6e-6]
        top.plot(
            [row["t"] * 1e6 for row in selected],
            [abs(row["iright"]) * 1e6 for row in selected],
            label=label,
            color=color,
            linestyle=linestyle,
            linewidth=2.0,
        )
    top.axhline(1.0, color=MUTED, linewidth=1.0, linestyle=":")
    top.axvline(1.8, color="#C8D0DC", linewidth=1.0)
    top.text(1.88, 7.45, "VDD 到达 1.8 V", color=MUTED, fontsize=8.5, va="top")
    top.text(0.15, 1.18, "正常电流判据 1 µA", color=MUTED, fontsize=8.5)
    top.annotate(
        "建立后约 7.15 µA",
        xy=(2.0, 7.15), xytext=(2.65, 5.25),
        arrowprops={"arrowstyle": "-", "color": MUTED, "linewidth": 0.9},
        color=INK, fontsize=9.5,
    )
    top.text(2.55, 0.42, "关断后停在零态附近", color=INK, fontsize=9.5)
    top.set_xlim(0, 6)
    top.set_ylim(-0.25, 8.1)
    top.set_xlabel("时间（µs）")
    top.set_ylabel("|I_RIGHT|（µA）")
    top.set_title("快电源斜坡：27 °C，VDD 在 1.8 µs 内升至 1.8 V", loc="left")
    top.legend(loc="lower right", frameon=False)
    style_axis(top)

    for tag, label, color, linestyle in (
        ("ramp_slow_p85c_off", "85 °C，启动管关断", ORANGE, "-."),
        ("ramp_slow_p27c_off", "27 °C，启动管关断", PURPLE, "--"),
    ):
        rows = read_waveform(tag)
        bottom.plot(
            [row["t"] * 1e3 for row in rows],
            [max(abs(row["iright"]) * 1e6, 1e-6) for row in rows],
            label=label,
            color=color,
            linestyle=linestyle,
            linewidth=2.0,
        )
    bottom.axhline(1.0, color=MUTED, linewidth=1.0, linestyle=":")
    hot = cases["ramp_slow_p85c_off"]
    hot_ready_ms = hot["ready_delay_us"] / 1e3
    bottom.annotate(
        f"85 °C 在约 {hot_ready_ms:.2f} ms 自启动",
        xy=(hot_ready_ms, 9.26), xytext=(10.1, 0.12),
        arrowprops={"arrowstyle": "-", "color": MUTED, "linewidth": 0.9},
        color=INK, fontsize=9.5,
    )
    bottom.text(8.7, 3.2e-6, "27 °C 仍为 pA 级电流", color=INK, fontsize=9.5)
    bottom.set_xlim(0, 18.2)
    bottom.set_ylim(1e-6, 30)
    bottom.set_yscale("log")
    bottom.yaxis.set_major_formatter(FuncFormatter(lambda value, _: f"{value:g}"))
    bottom.set_xlabel("时间（ms）")
    bottom.set_ylabel("|I_RIGHT|（µA，对数坐标）")
    bottom.set_title("慢电源斜坡：18 ms 上升，启动支路关断时仍可能自启动", loc="left")
    bottom.legend(loc="upper left", frameon=False)
    style_axis(bottom)

    fig.savefig(args.output, format=Path(args.output).suffix.lstrip(".") or "svg", bbox_inches="tight")
    print(f"wrote {args.output}")


if __name__ == "__main__":
    main()
