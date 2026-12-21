#!/usr/bin/env python3
"""Plot measured ngspice turn-off waveforms from generated CSV files."""

from __future__ import annotations

import argparse
import csv
from pathlib import Path

import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
COLORS = {"rb5k1": "#2C7BE5", "rb10k": "#E08A1E"}
LABELS = {"rb5k1": "Rb = 5.1 kΩ", "rb10k": "Rb = 10 kΩ"}


def read_waveform(case_id: str):
    path = RESULTS / case_id / "waveform.csv"
    with path.open() as f:
        rows = list(csv.DictReader(f))
    t = [float(row["time_us"]) for row in rows]
    ib = [float(row["ib_mA"]) for row in rows]
    ic = [float(row["ic_mA"]) for row in rows]
    on = sum(value for x, value in zip(t, ic) if 4.4 <= x <= 4.8) / sum(
        1 for x in t if 4.4 <= x <= 4.8
    )
    return t, [value / on for value in ic], ib


def read_switching():
    with (RESULTS / "switching_metrics.csv").open() as f:
        return {row["id"]: row for row in csv.DictReader(f)}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output-dir", type=Path, required=True)
    args = parser.parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)

    plt.rcParams["font.sans-serif"] = ["PingFang SC", "Hiragino Sans GB", "sans-serif"]
    plt.rcParams["axes.unicode_minus"] = False
    plt.rcParams["svg.hashsalt"] = "bjt-switch-base-resistor-saturation"

    metrics = read_switching()
    fig, (ax_ic, ax_ib) = plt.subplots(
        2, 1, figsize=(8.0, 6.2), sharex=True, gridspec_kw={"height_ratios": [1.25, 1]}
    )
    for case_id in ("rb5k1", "rb10k"):
        t, ic_norm, ib = read_waveform(case_id)
        color = COLORS[case_id]
        ts = float(metrics[case_id]["ts_storage_ns"])
        tf = float(metrics[case_id]["tf_off_ns"])
        label = f"{LABELS[case_id]}：ts = {ts:.1f} ns，tf = {tf:.1f} ns"
        ax_ic.plot(t, ic_norm, color=color, linewidth=2.0, label=label)
        ax_ib.plot(t, ib, color=color, linewidth=1.8, label=LABELS[case_id])

    ax_ic.axhline(0.9, color="#8A99A8", linewidth=1.0, linestyle="--")
    ax_ic.axhline(0.1, color="#8A99A8", linewidth=1.0, linestyle="--")
    ax_ic.text(4.95, 0.92, "90%", color="#66788A", fontsize=10, ha="left")
    ax_ic.text(4.95, 0.12, "10%", color="#66788A", fontsize=10, ha="left")
    ax_ic.set_ylabel("Ic / Ic(on)")
    ax_ic.set_ylim(-0.04, 1.08)
    ax_ic.set_xlim(4.9, 6.25)
    ax_ic.grid(axis="y", color="#E5EBF1", linewidth=0.8)
    ax_ic.legend(loc="upper right", frameon=False, fontsize=10)
    ax_ic.set_title("输入回落之后，集电极电流并未立刻消失", fontsize=14, pad=12)

    ax_ib.axhline(0, color="#8A99A8", linewidth=0.9)
    ax_ib.set_ylabel("Ib（mA，流入基极为正）")
    ax_ib.set_xlabel("时间（µs）")
    ax_ib.grid(axis="y", color="#E5EBF1", linewidth=0.8)
    ax_ib.legend(loc="lower right", frameon=False, fontsize=10)

    fig.text(
        0.01,
        0.01,
        "QNPN 通用教学模型；Vcc = 5 V，Rc = 1 kΩ，Vin：3.3 V → 0 V。",
        fontsize=10,
        color="#66788A",
    )
    fig.tight_layout(rect=(0, 0.04, 1, 1))
    output = args.output_dir / "bjt-switch-base-resistor-saturation-turnoff.svg"
    fig.savefig(output, format="svg", bbox_inches="tight")
    print(output.name)


if __name__ == "__main__":
    main()
