#!/usr/bin/env python3
"""Plot gm/Id-fT frontiers for five channel lengths and one L=0.15 um Vgs cut.

Requires matplotlib. Reads results/gmid_ft.csv and results/summary.json
produced by run_experiments.py.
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
GREEN = "#2E9E6B"
PURPLE = "#7A5BD4"
GRAY = "#5B6B8C"
RED = "#D9534F"

plt.rcParams["font.sans-serif"] = ["PingFang SC", "Hiragino Sans GB", "sans-serif"]
plt.rcParams["axes.unicode_minus"] = False


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", default=str(ROOT / "output-gmid-ft.svg"))
    args = parser.parse_args()

    rows = list(csv.DictReader((ROOT / "results" / "gmid_ft.csv").open()))
    summary = json.loads((ROOT / "results" / "summary.json").read_text())
    data = []
    for r in rows:
        data.append(
            {
                "L": float(r["L_um"]),
                "Vgs": float(r["Vgs_V"]),
                "Id": float(r["Id_A"]),
                "gmid": float(r["gm_over_id_per_V"]),
                "Cgg": float(r["Cgg_F"]),
                "fT": float(r["fT_Hz"]),
            }
        )
    valid = [r for r in data if r["Id"] >= 1e-9 and 0.0 < r["gmid"] <= 30.0]

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(9.4, 3.9), gridspec_kw={"wspace": 0.34})

    l_styles = {
        0.15: (BLUE, "L = 0.15 µm"),
        0.25: (ORANGE, "L = 0.25 µm"),
        0.5: (GREEN, "L = 0.5 µm"),
        1.0: (PURPLE, "L = 1 µm"),
        2.0: (GRAY, "L = 2 µm"),
    }
    for l_um, (color, label) in l_styles.items():
        pts = sorted([r for r in valid if abs(r["L"] - l_um) < 1e-9], key=lambda r: r["Vgs"])
        ax1.plot(
            [p["gmid"] for p in pts],
            [p["fT"] / 1e9 for p in pts],
            color=color,
            lw=1.7,
            label=label,
        )

    bw = summary["selection"]["bandwidth_first"]
    lp = summary["selection"]["low_power_first"]
    for pick, tag, text_xy in [
        (bw, "A 带宽优先", (3.2, 64.0)),
        (lp, "B 功耗优先", (23.2, 12.0)),
    ]:
        x = pick["gm_over_id_per_V"]
        y = pick["fT_Hz"] / 1e9
        ax1.plot([x], [y], marker="*", ms=11, color=RED, mec="white", mew=0.8, zorder=5)
        if tag.startswith("A"):
            label = f"A 带宽优先：{x:.1f} 1/V，{y:.1f} GHz"
        else:
            label = f"{tag}\n({x:.1f} 1/V, {y:.1f} GHz)"
        ax1.annotate(
            label,
            xy=(x, y),
            xytext=text_xy,
            textcoords="data",
            ha="left",
            va="bottom",
            fontsize=7.2,
            color=RED,
            arrowprops={"arrowstyle": "-", "lw": 0.7, "color": RED},
        )

    ax1.set_yscale("log")
    ax1.set_xlim(0, 30)
    ax1.set_ylim(0.01, 100)
    ax1.set_yticks([0.01, 0.1, 1, 10, 100])
    ax1.set_yticklabels(["0.01", "0.1", "1", "10", "100"])
    ax1.set_xticks([0, 5, 10, 15, 20, 25, 30])
    ax1.set_xlabel("跨导效率 gm/Id (1/V)")
    ax1.set_ylabel("特征频率 $f_T$ (GHz)")
    ax1.set_title("(a) 五个沟道长度的 gm/Id–fT 轨迹", fontsize=10.5)
    ax1.grid(True, ls=":", lw=0.6, color="#CBD5E1")
    ax1.legend(loc="lower left", fontsize=7.1, frameon=False)

    cut = sorted([r for r in valid if abs(r["L"] - 0.15) < 1e-9], key=lambda r: r["Vgs"])
    xs = [r["Vgs"] for r in cut]
    ax2.plot(xs, [r["gmid"] for r in cut], color=GREEN, lw=1.7, label="gm/Id（左轴）")
    ax2.set_xlim(0.28, 1.42)
    ax2.set_ylim(0, 32)
    ax2.set_xticks([0.4, 0.6, 0.8, 1.0, 1.2, 1.4])
    ax2.set_xlabel("栅源电压 $V_{GS}$ (V)")
    ax2.set_ylabel("跨导效率 gm/Id (1/V)", color=GREEN)
    ax2.tick_params(axis="y", colors=GREEN)
    ax2.grid(True, ls=":", lw=0.6, color="#CBD5E1")

    ax2r = ax2.twinx()
    ax2r.plot(xs, [r["fT"] / 1e9 for r in cut], color=BLUE, lw=1.7, label="fT（右轴）")
    ax2r.set_ylim(0, 62)
    ax2r.set_ylabel("特征频率 $f_T$ (GHz)", color=BLUE)
    ax2r.tick_params(axis="y", colors=BLUE)

    for pick, tag in [(lp, "B"), (bw, "A")]:
        v = pick["Vgs_V"]
        ax2.axvline(v, color=RED, ls="--", lw=0.9)
        ax2.text(v - 0.012, 0.96, f"{tag} {v:.2f} V", transform=ax2.get_xaxis_transform(),
                 ha="right", va="top", fontsize=7.2, color=RED)

    ax2.set_title("(b) 固定 L = 0.15 µm：Vgs 推高，fT 升、gm/Id 降", fontsize=10.5)
    handles, labels = ax2.get_legend_handles_labels()
    handles2, labels2 = ax2r.get_legend_handles_labels()
    ax2.legend(handles + handles2, labels + labels2, loc="center left", fontsize=7.4, frameon=False)

    fig.text(
        0.5,
        0.022,
        "注：仅取 Id ≥ 1 nA 的点作图；主口径 fT = gm/(2πCgg)，Cgg 来自 1 MHz 交流栅导纳；A、B 为正文两套选型规则选出的偏置点。",
        ha="center",
        fontsize=7.2,
        color=GRAY,
    )
    fig.subplots_adjust(left=0.075, right=0.92, top=0.90, bottom=0.24)
    out = Path(args.output)
    out.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(out, format="svg")
    print(f"Wrote {out}")


if __name__ == "__main__":
    main()
