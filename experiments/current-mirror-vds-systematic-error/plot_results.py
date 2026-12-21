#!/usr/bin/env python3
"""Plot measured Vds-dependent current-mirror error from result CSVs.

Requires matplotlib. The figure contains two different experiments:
(a) closed diode-input mirrors at Iref=50 uA, swept at the output;
(b) fixed-Vgs simple pair with independent input/output Vds sweeps.
"""

from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
BLUE = "#2C7BE5"
GREEN = "#2E9E6B"
ORANGE = "#E08A1E"
PURPLE = "#7A5BD4"
GRAY = "#5B6B8C"

plt.rcParams["font.sans-serif"] = ["PingFang SC", "Hiragino Sans GB", "Noto Sans CJK SC", "sans-serif"]
plt.rcParams["axes.unicode_minus"] = False


def read_csv(results_dir: Path, name: str) -> list[dict[str, str]]:
    with (results_dir / name).open(newline="") as handle:
        return list(csv.DictReader(handle))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", default=str(ROOT / "current-mirror-vds-ratio-sweep.svg"))
    parser.add_argument("--results-dir", type=Path, default=RESULTS)
    args = parser.parse_args()

    results_dir = args.results_dir
    metrics = json.loads((results_dir / "metrics.json").read_text())
    simple = read_csv(results_dir, "simple-output.csv")
    cascode = read_csv(results_dir, "cascode-output.csv")
    grid = read_csv(results_dir, "error_grid.csv")

    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(8.0, 7.4), gridspec_kw={"hspace": 0.42})

    for ax in (ax1, ax2):
        ax.axhspan(-1.0, 1.0, color=GREEN, alpha=0.075, zorder=0)
        ax.axhline(0.0, color=GRAY, lw=0.8, ls=":", zorder=1)
        ax.axhline(1.0, color=GREEN, lw=0.7, ls="--", alpha=0.65, zorder=1)
        ax.axhline(-1.0, color=GREEN, lw=0.7, ls="--", alpha=0.65, zorder=1)
        ax.grid(True, ls=":", lw=0.6, color="#CBD5E1", zorder=0)
        ax.set_axisbelow(True)

    xs = [float(row["vout"]) for row in simple]
    ys = [float(row["error_pct"]) for row in simple]
    ax1.plot(xs, ys, color=BLUE, lw=1.8, label="普通镜")
    xs = [float(row["vout"]) for row in cascode]
    ys = [float(row["error_pct"]) for row in cascode]
    ax1.plot(xs, ys, color=GREEN, lw=1.8, label="标准自偏置 cascode")

    simple_metrics = metrics["metrics"]["simple"]
    minus = simple_metrics["lower_minus1pct_vout"]
    plus = simple_metrics["upper_plus1pct_vout"]
    vsat_cascode = metrics["metrics"]["cascode"]["vsat_boundary_vout"]
    ax1.scatter([minus, plus], [-1.0, 1.0], s=28, color=BLUE, edgecolor="white", linewidth=0.8, zorder=4)
    ax1.annotate(f"−1% @ {minus:.3f} V", xy=(minus, -1.0), xytext=(8, -18),
                 textcoords="offset points", fontsize=8.0, color=BLUE)
    ax1.annotate(f"+1% @ {plus:.3f} V", xy=(plus, 1.0), xytext=(-92, 18),
                 textcoords="offset points", fontsize=8.0, color=BLUE)
    ax1.axvline(vsat_cascode, color=PURPLE, lw=1.1, ls="-.")
    ax1.text(vsat_cascode + 0.025, -11.3, f"cascode 饱和下限 {vsat_cascode:.3f} V",
             fontsize=8.0, color=PURPLE)

    ax1.set_xlim(0.15, 1.82)
    ax1.set_ylim(-12.5, 6.3)
    ax1.set_xticks([0.2, 0.4, 0.6, 0.8, 1.0, 1.2, 1.4, 1.6, 1.8])
    ax1.set_xlabel("输出端电压 $V_{out}$ (V)")
    ax1.set_ylabel("$I_{out}$ 相对 50 µA 的误差 (%)")
    ax1.set_title("(a) 二极管输入、固定 $I_{ref}=50$ µA 的输出摆幅扫描", fontsize=10.5)
    ax1.legend(loc="upper left", fontsize=8.4, frameon=False)

    styles = {
        0.6: {"color": ORANGE, "label": "$V_{ds1}=0.6$ V"},
        1.0: {"color": BLUE, "label": "$V_{ds1}=1.0$ V"},
        1.4: {"color": PURPLE, "label": "$V_{ds1}=1.4$ V"},
    }
    for vds1, style in styles.items():
        rows = [row for row in grid if abs(float(row["vds1"]) - vds1) < 1e-9]
        rows.sort(key=lambda row: float(row["vds2"]))
        xs = [float(row["vds2"]) for row in rows]
        ys = [float(row["error_pct"]) for row in rows]
        ax2.plot(xs, ys, color=style["color"], lw=1.7, label=style["label"])
        ax2.scatter([vds1], [0.0], s=26, color=style["color"], edgecolor="white",
                    linewidth=0.8, zorder=4)

    ax2.set_xlim(0.35, 1.65)
    ax2.set_ylim(-6.7, 6.0)
    ax2.set_xticks([0.4, 0.6, 0.8, 1.0, 1.2, 1.4, 1.6])
    ax2.set_xlabel("输出侧漏源电压 $V_{ds2}$ (V)")
    ax2.set_ylabel("$I_2/I_1-1$ (%)")
    ax2.set_title("(b) 固定 $V_{gs}=0.7660$ V，独立改变两侧 $V_{ds}$", fontsize=10.5)
    ax2.legend(loc="upper left", fontsize=8.2, frameon=False, ncol=1)

    fig.text(
        0.5,
        0.018,
        "条件：Sky130 nfet_01v8，W=10 µm、L=1 µm，TT、27 °C；输出扫描步长 1 mV。"
        "绿带为 ±1%；（a）圆点为普通镜 ±1% 交点，（b）圆点为等 Vds 的 1:1 位置。",
        ha="center",
        fontsize=7.8,
        color=GRAY,
    )
    fig.savefig(args.output, format="svg", bbox_inches="tight", pad_inches=0.16)
    print(f"Wrote {args.output}")


if __name__ == "__main__":
    main()
