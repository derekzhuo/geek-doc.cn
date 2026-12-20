#!/usr/bin/env python3
"""Plot Vth vs Vds for two channel lengths and the DIBL share of gds.

Requires matplotlib. Reads results/vth_vds.csv, results/decomp.csv and
results/metrics.json produced by run_experiments.py.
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
BLUE = "#2C7BE5"
ORANGE = "#E08A1E"
GRAY = "#5B6B8C"

plt.rcParams["font.sans-serif"] = ["PingFang SC", "Hiragino Sans GB", "sans-serif"]
plt.rcParams["axes.unicode_minus"] = False


def load_csv(name: str) -> list[dict]:
    with (ROOT / "results" / name).open() as fh:
        return list(csv.DictReader(fh))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", default=str(ROOT / "results" / "output-conductance-dibl.svg"))
    args = parser.parse_args()

    vth_rows = load_csv("vth_vds.csv")
    decomp = load_csv("decomp.csv")
    metrics = json.loads((ROOT / "results" / "metrics.json").read_text())

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(9.4, 3.9), gridspec_kw={"wspace": 0.32})

    styles = {
        2.0: {"color": BLUE, "marker": "o", "label": "L = 2 µm"},
        0.25: {"color": ORANGE, "marker": "s", "label": "L = 0.25 µm"},
    }
    for case in metrics["cases"]:
        l_um = case["l_um"]
        st = styles[l_um]
        pts = [(float(r["vds_v"]), float(r["vth_v"])) for r in vth_rows if abs(float(r["l_um"]) - l_um) < 1e-9]
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        ax1.plot(
            xs,
            ys,
            color=st["color"],
            marker=st["marker"],
            ms=4.6,
            lw=1.7,
            label=f"{st['label']}（DIBL {case['dibl_local_mv_per_v']:.1f} mV/V）",
        )
        dx, dy, ha = (7, 5, "left") if l_um == 2.0 else (7, 6, "left")
        ax1.annotate(f"{ys[0]:.3f} V", xy=(xs[0], ys[0]), xytext=(dx, dy), textcoords="offset points",
                     ha=ha, fontsize=7.5, color=st["color"])
        ax1.annotate(f"{ys[-1]:.3f} V", xy=(xs[-1], ys[-1]), xytext=(-6, -13), textcoords="offset points",
                     ha="right", fontsize=7.5, color=st["color"])

    ax1.set_xlim(-0.03, 1.86)
    ax1.set_ylim(0.495, 0.650)
    ax1.set_xlabel("漏源电压 $V_{DS}$ (V)")
    ax1.set_ylabel("阈值电压 $V_{TH}$ (V)")
    ax1.set_title("(a) Vth 随 Vds 下移，饱和区近似线性", fontsize=10.5)
    ax1.grid(True, ls=":", lw=0.6, color="#CBD5E1")
    ax1.legend(loc="center right", bbox_to_anchor=(0.99, 0.36), fontsize=7.10, frameon=False)

    vgs_values = sorted({float(r["vgs_v"]) for r in decomp})
    x = list(range(len(vgs_values)))
    width = 0.32
    for offset, l_um, color, label in [(-width / 2, 2.0, BLUE, "L = 2 µm"), (width / 2, 0.25, ORANGE, "L = 0.25 µm")]:
        vals = []
        for vgs in vgs_values:
            row = next(
                r for r in decomp if abs(float(r["l_um"]) - l_um) < 1e-9 and abs(float(r["vgs_v"]) - vgs) < 1e-9
            )
            vals.append(float(row["dibl_fraction_pct"]))
        bars = ax2.bar([xi + offset for xi in x], vals, width=width, color=color, alpha=0.92, label=label)
        for bar, v in zip(bars, vals):
            ax2.annotate(
                f"{v:.1f}%",
                xy=(bar.get_x() + bar.get_width() / 2, v),
                xytext=(0, 3),
                textcoords="offset points",
                ha="center",
                va="bottom",
                fontsize=7.2,
                color=color,
            )

    ax2.axhline(100.0, color=GRAY, ls=":", lw=1.1)
    ax2.text(len(x) - 0.52, 101.5, "100%", ha="right", fontsize=7.4, color=GRAY)
    ax2.set_xticks(x)
    ax2.set_xticklabels([f"{v:.1f}" for v in vgs_values])
    ax2.set_xlim(-0.55, len(x) - 0.45)
    ax2.set_ylim(0, 126)
    ax2.set_yticks([0, 20, 40, 60, 80, 100, 120])
    ax2.set_xlabel("栅源电压 $V_{GS}$ (V)")
    ax2.set_ylabel("DIBL 项 / gds (%)")
    ax2.set_title("(b) gm·DIBL 对 gds 的贡献占比（Vds=1.4 V）", fontsize=10.5)
    ax2.grid(True, axis="y", ls=":", lw=0.6, color="#CBD5E1")
    ax2.legend(loc="upper right", fontsize=7.4, frameon=False)

    fig.text(
        0.5,
        0.025,
        "注：L=2 µm、Vgs=0.8 V 的 109.7% 为一阶近似越界（残差 −0.15 µS，与 gds 的 1.55 µS 相比约 10%）。",
        ha="center",
        fontsize=7.2,
        color=GRAY,
    )

    fig.subplots_adjust(left=0.075, right=0.985, top=0.90, bottom=0.25)
    out = Path(args.output)
    out.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(out, format="svg")
    print(f"Wrote {out}")


if __name__ == "__main__":
    main()
