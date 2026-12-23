#!/usr/bin/env python3
"""Plot forward and reverse sweeps from results/iv-25.csv and iv-75.csv."""

from pathlib import Path

import matplotlib.pyplot as plt


BASE = Path(__file__).resolve().parent
RESULTS = BASE / "results"


def read_sweep(path):
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        fields = line.replace(",", " ").split()
        if len(fields) < 2:
            continue
        try:
            values = [float(item) for item in fields]
        except ValueError:
            continue
        rows.append((values[0], values[-1]))
    rows.sort()
    return rows


def main():
    plt.rcParams["font.sans-serif"] = [
        "PingFang SC",
        "Hiragino Sans GB",
        "Microsoft YaHei",
        "sans-serif",
    ]
    plt.rcParams["axes.unicode_minus"] = False
    plt.rcParams["svg.fonttype"] = "none"

    fig, axes = plt.subplots(1, 2, figsize=(7.4, 3.7), constrained_layout=True)
    colors = {25: "#2C7BE5", 75: "#D9534F"}

    for temperature in (25, 75):
        rows = read_sweep(RESULTS / f"iv-{temperature}.csv")
        forward = [(v, i) for v, i in rows if 0.2 <= v <= 1.2 and i > 0]
        reverse = [(v, abs(i)) for v, i in rows if -5.0 <= v <= -0.2 and i < 0]
        label = f"{temperature}°C"

        axes[0].semilogy(
            [v for v, _ in forward],
            [i for _, i in forward],
            color=colors[temperature],
            linewidth=1.9,
            label=label,
        )
        axes[1].semilogy(
            [v for v, _ in reverse],
            [i for _, i in reverse],
            color=colors[temperature],
            linewidth=1.9,
            label=label,
        )

    axes[0].set_title("正向扫描：半对数电流坐标", fontsize=11)
    axes[0].set_xlabel("正向电压 V / V")
    axes[0].set_ylabel("二极管电流 |I| / A")
    axes[0].set_xlim(0.2, 1.2)
    axes[0].set_ylim(1e-12, 1.2)
    axes[0].axhline(1e-3, color="#5B6B8C", linewidth=0.8, linestyle="--")
    axes[0].text(0.215, 1.25e-3, "1 mA", fontsize=8, color="#5B6B8C")

    axes[1].set_title("反向扫描：电流绝对值", fontsize=11)
    axes[1].set_xlabel("反向电压 V / V")
    axes[1].set_ylabel("反向电流 |I| / A")
    axes[1].set_xlim(-5.0, -0.2)
    axes[1].set_ylim(5e-15, 2e-11)

    for ax in axes:
        ax.grid(True, which="both", alpha=0.22, linewidth=0.6)
        ax.tick_params(labelsize=9)
        ax.legend(frameon=False, fontsize=9, loc="upper right" if ax is axes[1] else "lower right")

    output = RESULTS / "iv-curves.svg"
    fig.savefig(output, format="svg", metadata={"Date": None})
    print(f"wrote {output}")


if __name__ == "__main__":
    main()
