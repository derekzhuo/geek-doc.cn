#!/usr/bin/env python3
"""Plot the measured ngspice vectors as self-contained SVG charts."""

from __future__ import annotations

import argparse
import csv
from collections import defaultdict
from pathlib import Path

import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
COLORS = {-40: "#2C7BE5", 25: "#2E9E6B", 85: "#D9534F"}
MARKERS = {-40: "o", 25: "s", 85: "^"}
TARGET_MA = (10, 100, 1000)

plt.rcParams["font.sans-serif"] = ["PingFang SC", "Hiragino Sans GB", "sans-serif"]
plt.rcParams["axes.unicode_minus"] = False
plt.rcParams["font.size"] = 10


def read_csv(name: str) -> list[dict[str, str]]:
    with (RESULTS / name).open(newline="") as handle:
        return list(csv.DictReader(handle))


def group_rows(rows: list[dict[str, str]], x_key: str, y_key: str):
    groups: dict[int, list[tuple[float, float]]] = defaultdict(list)
    for row in rows:
        groups[int(row["temp_c"])].append((float(row[x_key]), float(row[y_key])))
    return {temp: sorted(points) for temp, points in groups.items()}


def plot_forward(output_dir: Path) -> None:
    curves = group_rows(read_csv("forward_iv.csv"), "current_a", "vf_v")
    points = read_csv("forward_points.csv")
    power = group_rows(read_csv("forward_iv.csv"), "current_a", "power_w")

    fig, (ax_v, ax_p) = plt.subplots(2, 1, figsize=(7.2, 6.0), sharex=True)
    for temp, data in curves.items():
        x = [item[0] * 1000 for item in data]
        y = [item[1] for item in data]
        ax_v.plot(x, y, color=COLORS[temp], linewidth=1.8, label=f"Tj = {temp} °C")
        selected = [
            (float(row["current_a"]) * 1000, float(row["vf_v"]))
            for row in points
            if int(row["temp_c"]) == temp
        ]
        ax_v.scatter(
            [item[0] for item in selected],
            [item[1] for item in selected],
            color=COLORS[temp],
            marker=MARKERS[temp],
            s=28,
            zorder=3,
        )

    ax_v.scatter(
        [1000], [1.0], marker="D", s=46, color="#222222", zorder=4,
        label="1N4001 手册最大值：1 A、1.0 V",
    )
    ax_v.annotate(
        "仅 1 A 测试点，不是整条上限曲线",
        xy=(1000, 1.0), xytext=(145, 1.105),
        arrowprops={"arrowstyle": "->", "color": "#555555", "lw": 0.8},
        fontsize=9, color="#333333",
    )
    ax_v.set_ylabel("正向压降 Vf（V）")
    ax_v.set_ylim(0.48, 1.16)
    ax_v.grid(True, which="both", alpha=0.22)
    ax_v.legend(loc="lower right", fontsize=8.5, frameon=False)
    ax_v.set_title("固定正向电流下的 Vf 与功耗（教学模型，固定结温）", fontsize=11)

    for temp, data in power.items():
        x = [item[0] * 1000 for item in data]
        y = [item[1] * 1000 for item in data]
        ax_p.plot(x, y, color=COLORS[temp], linewidth=1.8, label=f"Tj = {temp} °C")
        selected = [
            (float(row["current_a"]) * 1000, float(row["power_w"]) * 1000)
            for row in points
            if int(row["temp_c"]) == temp
        ]
        ax_p.scatter(
            [item[0] for item in selected],
            [item[1] for item in selected],
            color=COLORS[temp], marker=MARKERS[temp], s=28, zorder=3,
        )
    ax_p.set_xscale("log")
    ax_p.set_xlim(5, 1000)
    ax_p.set_xticks(list(TARGET_MA), labels=["10", "100", "1000"])
    ax_p.set_xlabel("正向电流 IF（mA，对数坐标）")
    ax_p.set_ylabel("二极管功耗 Vf × IF（mW）")
    ax_p.grid(True, which="both", alpha=0.22)
    ax_p.legend(loc="upper left", fontsize=8.5, frameon=False)

    fig.tight_layout()
    fig.savefig(output_dir / "diode-forward-drop-reverse-voltage-forward.svg")
    plt.close(fig)


def plot_reverse(output_dir: Path) -> None:
    leakage = group_rows(read_csv("reverse_iv.csv"), "vr_v", "ir_a")
    fig, (ax_i, ax_b) = plt.subplots(1, 2, figsize=(7.2, 3.8))

    for temp, data in leakage.items():
        selected = [(v, i * 1e9) for v, i in data if 5 <= v <= 60 and i > 0]
        ax_i.semilogy(
            [item[0] for item in selected],
            [item[1] for item in selected],
            color=COLORS[temp], linewidth=1.7, label=f"Tj = {temp} °C",
        )
    ax_i.axvline(50, color="#5B6B8C", linestyle="--", linewidth=1.0)
    ax_i.text(50.8, 2e-3, "1N4001\n额定 50 V", fontsize=8, color="#5B6B8C")
    ax_i.set_xlim(5, 60)
    ax_i.set_ylim(1e-3, 1e4)
    ax_i.set_xlabel("反向电压 VR（V）")
    ax_i.set_ylabel("反向漏电 |IR|（nA，对数坐标）")
    ax_i.set_title("50 V 附近的漏电随温度上升", fontsize=10)
    ax_i.grid(True, which="both", alpha=0.22)
    ax_i.legend(loc="upper left", fontsize=8, frameon=False)

    data = leakage[25]
    selected = [(v, i * 1e3) for v, i in data if 5 <= v <= 80 and i > 0]
    ax_b.semilogy(
        [item[0] for item in selected],
        [item[1] for item in selected],
        color=COLORS[25], linewidth=1.8,
    )
    ax_b.axhline(1.0, color="#D9534F", linestyle="--", linewidth=1.0)
    ax_b.axvline(50, color="#5B6B8C", linestyle="--", linewidth=1.0)
    ax_b.set_xlim(5, 80)
    ax_b.set_ylim(1e-9, 1e4)
    ax_b.set_xlabel("反向电压 VR（V）")
    ax_b.set_ylabel("模型反向电流 |IR|（mA，对数坐标）")
    ax_b.set_title("25 °C：击穿拐点不是工作电压", fontsize=10)
    ax_b.grid(True, which="both", alpha=0.22)
    ax_b.annotate(
        "1 mA 判据约 75.6 V", xy=(75.6, 1.0), xytext=(20, 30),
        arrowprops={"arrowstyle": "->", "color": "#555555", "lw": 0.8},
        fontsize=8.5,
    )

    fig.tight_layout()
    fig.savefig(output_dir / "diode-forward-drop-reverse-voltage-reverse.svg")
    plt.close(fig)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output-dir", type=Path, default=RESULTS)
    args = parser.parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    plot_forward(args.output_dir)
    plot_reverse(args.output_dir)
    print(f"Wrote SVG charts to {args.output_dir}")


if __name__ == "__main__":
    main()
