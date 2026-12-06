#!/usr/bin/env python3
"""Plot RC oscillator metrics: period vs comparator delay (with analytic fit),
and frequency vs supply / temperature. Reads metrics.csv from this directory."""
import pathlib

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

plt.rcParams["font.sans-serif"] = ["PingFang SC", "Heiti SC", "Arial Unicode MS", "sans-serif"]
plt.rcParams["axes.unicode_minus"] = False
BLUE = "#2C7BE5"
RED = "#D9534F"
GREEN = "#2E9E6B"
ORANGE = "#E08A1E"
GRAY = "#5B6B8C"

HERE = pathlib.Path(__file__).parent
OUT = pathlib.Path("/Users/derekzhuo/Project/performance_profile/public/diagrams")

import csv
with open(HERE / "metrics.csv") as fh:
    rows = {r["tag"]: r for r in csv.DictReader(fh)}

def f(tag, key):
    return float(rows[tag][key])

# ---------- figure 1: period vs comparator delay, fit vs analytic ----------
tags = ["d0", "d50", "d100", "d200", "d500"]
tpc = np.array([f(t, "tpc_ns") for t in tags])
Tq = np.array([f(t, "Tq_us") for t in tags]) * 1e3  # ns
b, a = np.polyfit(tpc, Tq, 1)
xx = np.linspace(0, 520, 100)

fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(7.2, 6.0), height_ratios=[3, 1.2], sharex=True)
ax1.plot(xx, a + b * xx, color=BLUE, lw=2, label=f"线性拟合 T = {a:.1f} + {b:.4f}·tpc")
ax1.plot(xx, 26400 + 4.0 * xx, color=GRAY, lw=1.6, ls="--", label="解析关系 T = T0 + 4·tpc")
ax1.scatter(tpc, Tq, color=RED, s=52, zorder=5, label="ngspice 实测周期")
for x, y in zip(tpc, Tq):
    ax1.annotate(f"{y:.1f}", (x, y), textcoords="offset points", xytext=(0, 8),
                 ha="center", fontsize=8.5, color=GRAY)
ax1.set_ylabel("振荡周期 T (ns)")
ax1.set_title("比较器传播延迟如何进入周期：每增加 1ns 延迟，周期增加约 4ns")
ax1.grid(alpha=0.25)
ax1.legend(fontsize=9, loc="upper left")

resid = Tq - (a + b * tpc)
ax2.axhline(0, color=GRAY, lw=1)
ax2.bar(tpc, resid, width=14, color=GREEN, alpha=0.85)
for x, r in zip(tpc, resid):
    ax2.annotate(f"{r:+.2f}", (x, r), textcoords="offset points",
                 xytext=(0, 6 if r >= 0 else -12), ha="center", fontsize=8)
ax2.set_xlabel("比较器传播延迟 tpc (ns)")
ax2.set_ylabel("拟合残差 (ns)")
ax2.set_ylim(-6, 6)
ax2.grid(alpha=0.25)
fig.tight_layout()
fig.savefig(OUT / "rc-osc-delay-period-fit.svg", bbox_inches="tight")
plt.close(fig)

# ---------- figure 2: frequency vs supply and temperature ----------
fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(7.6, 3.4))

v_tags = ["v25", "d50", "v50"]
vdd = [f(t, "vdd") for t in v_tags]
fv = [f(t, "f_khz") for t in v_tags]
fid_v = [1e3 / f(t, "Tideal_us") for t in v_tags]
ax1.plot(vdd, fid_v, color=GRAY, ls="--", marker="o", ms=5, lw=1.5, label="零延迟理想频率")
ax1.plot(vdd, fv, color=BLUE, marker="s", ms=6, lw=2, label="tpc=50ns 实测频率")
for x, y in zip(vdd, fv):
    ax1.annotate(f"{y:.2f}", (x, y), textcoords="offset points", xytext=(0, 8),
                 ha="center", fontsize=8.5, color=BLUE)
ax1.set_xlabel("电源电压 VDD (V)")
ax1.set_ylabel("振荡频率 (kHz)")
ax1.set_title("频率-电源：门限比例于 VDD，频率近似反比 VDD")
ax1.grid(alpha=0.25)
ax1.legend(fontsize=8.5)

t_tags = ["tm40", "d50", "t85"]
temp = [f(t, "temp") for t in t_tags]
ft = [f(t, "f_khz") for t in t_tags]
ax2.plot(temp, ft, color=ORANGE, marker="D", ms=6, lw=2, label="tpc=50ns 实测频率")
for x, y in zip(temp, ft):
    ax2.annotate(f"{y:.2f}", (x, y), textcoords="offset points", xytext=(0, 8),
                 ha="center", fontsize=8.5, color=ORANGE)
ax2.set_xlabel("温度 (°C)")
ax2.set_ylabel("振荡频率 (kHz)")
ax2.set_title("频率-温度：偏置电流 −1000ppm/°C 模型下单调下移")
ax2.grid(alpha=0.25)
ax2.legend(fontsize=8.5)

fig.tight_layout()
fig.savefig(OUT / "rc-osc-supply-temp-frequency.svg", bbox_inches="tight")
plt.close(fig)
print("saved two SVGs to", OUT)
