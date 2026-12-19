#!/usr/bin/env python3
"""Plot steady-state output voltage and D1 current from ngspice rawfiles."""

from __future__ import annotations

import argparse
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt

from run_experiments import CASES, RESULTS, WINDOW_START, read_raw

COLORS = {60: "#D9534F", 120: "#2C7BE5"}
LINESTYLES = {470: "--", 2200: "-"}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--output",
        type=Path,
        default=RESULTS / "waveforms.svg",
        help="output SVG path (default: results/waveforms.svg)",
    )
    args = parser.parse_args()

    plt.rcParams["font.sans-serif"] = [
        "PingFang SC",
        "Hiragino Sans GB",
        "Arial Unicode MS",
        "DejaVu Sans",
    ]
    plt.rcParams["axes.unicode_minus"] = False
    plt.rcParams["svg.fonttype"] = "path"

    fig, (ax_v, ax_i) = plt.subplots(
        2, 1, figsize=(10, 7.2), sharex=True, gridspec_kw={"height_ratios": [1.15, 1]}
    )

    for case in CASES:
        raw = RESULTS / f"{case['id']}.raw"
        data = read_raw(raw)
        points = [
            i
            for i, t in enumerate(data["time"])
            if WINDOW_START - 1e-10 <= t <= WINDOW_START + 0.020 + 1e-10
        ]
        time_ms = [(data["time"][i] - WINDOW_START) * 1000 for i in points]
        vout = [data["v(out)"][i] for i in points]
        idiode = [data["i(@d1[id])"][i] for i in points]
        label = f"C={case['c_uf']} µF，R={case['r_ohm']} Ω"
        color = COLORS[case["r_ohm"]]
        linestyle = LINESTYLES[case["c_uf"]]
        ax_v.plot(time_ms, vout, label=label, color=color, ls=linestyle, lw=1.8)
        ax_i.plot(time_ms, idiode, label=label, color=color, ls=linestyle, lw=1.8)

    ax_v.set_ylabel("输出电压 vOUT（V）")
    ax_v.set_title("桥式整流电容滤波：一个 20 ms 输入周期的稳态波形", fontsize=15)
    ax_v.grid(True, alpha=0.25)
    ax_v.legend(loc="upper right", ncol=2, fontsize=9, framealpha=0.92)
    ax_i.set_ylabel("D1 正向电流（A）")
    ax_i.set_xlabel("相对 1.12 s 的时间（ms）")
    ax_i.set_xlim(0, 20)
    ax_i.set_xticks(range(0, 21, 2))
    ax_i.grid(True, alpha=0.25)
    ax_i.axhline(0, color="#5B6B8C", lw=0.8)

    fig.text(
        0.5,
        0.015,
        "12 Vrms、50 Hz；通用教学二极管模型，27 °C；不含变压器漏感、电容 ESR 与反向恢复。",
        ha="center",
        fontsize=9,
        color="#5B6B8C",
    )
    fig.tight_layout(rect=(0, 0.045, 1, 1))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(args.output)
    print(f"Wrote {args.output}")


if __name__ == "__main__":
    main()
