# 稳压管限流电阻工作点计算（BZX55C5V1）

配套主站文档：`chip-design/beginner/zener-diode-current-limiting.md`（同一算例也用于公众号电路基础稿）。

## 这个实验回答什么

输入 12 V ±10%、负载 0~20 mA，用 BZX55C5V1（标称 5.1 V，Vz@5 mA = 4.8~5.4 V，
Ptot = 500 mW，Zzt@5 mA ≤ 35 Ω）稳压时，限流电阻 Rs 取多大才能在轻载高压时不烧稳压管、
重载低压时不退出稳压区？电阻 ±5% 容差与 Vz 个体容差叠加后，窗口还剩多少？

## 文件

- `zener_series_r.cjs`：一阶手算脚本，纯 Node.js 无依赖，输出窗口、四个工作点与负载调整概算。
- `run_experiments.py`：Python 标准库脚本，复算解析窗口，并调用 ngspice 47 跑教学模型的
  IV 曲线、54 组容差角点、Rs 60~300 Ω 扫描、负载/线性调整率曲线和两张 `.print` 表；
  生成 `results/*.cir`、`results/*.log`、`results/*.csv`、`results/metrics.json`。
- `plot_results.py`：matplotlib 绘图脚本，读 CSV 输出窗口图与调整率图两张 SVG。
- `results/`：脚本生成的网表、原始日志、汇总 CSV/JSON 与 `run1.log`。
- `results.json`：`zener_series_r.cjs` 的首次一阶输出快照。

## 复现

```bash
node zener_series_r.cjs > results.json
python3 run_experiments.py
python3 plot_results.py --output-dir <站点 public/diagrams 目录>
```

`run_experiments.py` 只需 Python 标准库与 PATH 中的 `ngspice`；`plot_results.py` 需要 matplotlib
与 PingFang SC 字体。本机实测：ngspice-47、Python 3.15.2（标准库）、Python 3.13.7 + matplotlib 3.11.2。

## 模型

- 稳压管：单只反向二极管，`BV` 参数 4.78 / 5.08 / 5.38 V 三档，分别对应 Vz(5 mA)=4.8 / 5.1 / 5.4 V；
  `IBV=5m N=6 RS=4`，在 5 mA 处给出 Vz=5.100 V 与 4~6 mA 中心差分动态电阻 35.5 Ω
  （解析斜率 `N·Vt/IBV+RS = 35.0 Ω`），对齐手册 Vz@IZT 与 Zzt 上限。
- 负载：理想电流吸收器 0 / 20 mA（恒流最坏口径），不是实测电阻负载；电流源负载不随 Vz 下跌而减小。
- 温度固定 27 °C，不含温升、热漂移与电阻温漂；Vz 容差用整体平移 `BV ±0.30 V` 表示。
- 收敛选项：`reltol=1e-6 abstol=1e-14 vntol=1e-9`。

## 关键结果

- 解析窗口：按 Vz=5.1 V 一阶 **82.6 ~ 228 Ω**；按 Vz 上限 5.4 V 保守 **84.2 ~ 216 Ω**；
  窗口内 E12 值 91/100/120/150/180 Ω，取 **150 Ω**（±5% → 142.5~157.5 Ω）。
- ngspice 仿真窗口（1 Ω 网格）：低 Vz 单元 86~240 Ω，标称单元 87~228 Ω，高 Vz 单元 87~216 Ω；
  三档交集 **87~216 Ω**。下边界比固定 5.1 V 解析值（82.6 Ω）高，因为软膝模型里 Vz 随大电流上抬，
  同样 Rs 下 Pz 更大。
- 标称单元 Rs=150 Ω 四个工作点（仿真 / 一阶固定 5.1 V 对照）：
  - 10.8 V、20 mA：Vz=5.331 V，Iz=16.5 mA，Pz=87.8 mW，Pr=199.4 mW（一阶 18.0 mA / 92 mW / 217 mW）
  - 13.2 V、空载：Vz=5.640 V，Iz=50.4 mA，Pz=284.3 mW，Pr=381.0 mW（一阶 54.0 mA / 275 mW / 437 mW）
  - 12 V、20 mA：Vz=5.418 V，Iz=23.9 mA，Pz=129.4 mW，Pr=288.8 mW
  - 12 V、空载：Vz=5.584 V，Iz=42.8 mA，Pz=238.8 mW，Pr=274.4 mW
- 容差合并 54 个角点全部满足 Iz ≥ 5 mA 与 Pz ≤ 500 mW：最坏 Iz=13.1 mA（高 Vz 单元、Rs=157.5 Ω、
  10.8 V/20 mA）；最大 Pz=302.7 mW（高 Vz 单元、Rs=142.5 Ω、13.2 V 空载）；
  最大电阻耗散 **445.8 mW** 出现在低 Vz 单元、Rs=142.5 Ω、13.2 V/20 mA（低 Vz 使 Rs 压降更大），
  因此限流电阻应选 ≥1/2 W，工程上优先 1 W。
- 输出并非钉死在 5.1 V：Rs=150 Ω、标称单元下 12 V 时负载 0→20 mA 使 Vz 降 **166 mV**；
  20 mA 时 Vin 10.8→13.2 V 使 Vz 升 **160 mV**；54 个角点 Vz 分布 **5.033 ~ 5.944 V**。
  手册 Zzt=35 Ω 上限按 `ΔIz·(Zzt∥Rs)` 折算的负载波动保守上限约 568 mV（不计 Rs 时 700 mV），
  仿真的 166 mV 更低，是因为模型动态电阻在 20~40 mA 区已明显低于 5 mA 处的 35 Ω。

## 边界

这是可复现的教学模型计算，不是具体电路的热实测或效率实测；仿真未包含稳压管温漂、自热、
导线与电源内阻、后级电容与动态负载阶跃。输出短路时 Rs 承受约 `Vin/Rs` 的电流，需另行校核。
