#!/usr/bin/env python3
# 资源对照图：数值来自 run-metrics.sh 的 synth -flatten + stat 实测（run2-metrics.log）
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

plt.rcParams["font.sans-serif"] = ["PingFang SC", "Heiti SC", "Arial Unicode MS"]
plt.rcParams["axes.unicode_minus"] = False

scenes = ["显式 binary", "显式 one-hot", "无属性 auto", "手工 one-hot"]
state_ff = [3, 6, 6, 6]          # $_DFF_P_ / $_SDFF_ 个数（状态触发器）
total_cells = [45, 32, 32, 32]   # Number of cells
wire_bits = [48, 35, 35, 35]     # Number of wire bits

BLUE = "#2C7BE5"
ORANGE = "#E08A1E"
GREEN = "#2E9E6B"

x = np.arange(len(scenes))
w = 0.26
fig, ax = plt.subplots(figsize=(9, 4.6), dpi=150)
b1 = ax.bar(x - w, state_ff, w, label="状态触发器数", color=BLUE)
b2 = ax.bar(x, total_cells, w, label="总单元格数", color=ORANGE)
b3 = ax.bar(x + w, wire_bits, w, label="线网比特数", color=GREEN)

for bars in (b1, b2, b3):
    for r in bars:
        ax.annotate(f"{int(r.get_height())}",
                    (r.get_x() + r.get_width() / 2, r.get_height()),
                    ha="center", va="bottom", fontsize=9)

ax.set_xticks(x)
ax.set_xticklabels(scenes)
ax.set_ylabel("数量")
ax.set_title("同一只六状态 Moore FSM 四种写法的综合资源对照（Yosys synth -flatten 实测）")
ax.set_ylim(0, 55)
ax.legend()
ax.grid(axis="y", linestyle="--", alpha=0.35)
fig.tight_layout()
fig.savefig("metrics-resource.svg", format="svg")
print("wrote metrics-resource.svg")
