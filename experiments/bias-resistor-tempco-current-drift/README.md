# 偏置电阻温度系数与自偏置电流漂移（Sky130 ngspice）

**对应教程**：https://geek-doc.cn/chip-design/intermediate/bias-resistor-tempco-current-drift.html

这组实验先独立测量 Sky130 xhigh 多晶电阻的二端阻值随温度的变化，再把同一只电阻放入 β 倍增自偏置环路，比较完整温度模型与零温度系数副本。实验同时记录左右支路电流、栅源电压、电阻压降、MOS 的 `Vds/Vdsat` 和固定电流下的 `Vgs(T)`，用于区分电阻温度项与 MOS 工作点变化。

> 所有数据均为固定 TT 工艺角、typical r+c 模型、VDD=1.8 V 下的 ngspice 直流仿真，不是硅片测量，也不覆盖全部工艺角、电源电压、失配和长期可靠性。−40 至 125 °C 是本次扫描区间，不是器件或芯片的温度规格承诺。

## 固定条件

| 项目 | 设置 |
|---|---|
| 模拟器 | ngspice-42 |
| PDK | SkyWater skywater-pdk，commit `7198cf647113f56041e02abf3eb623692820c5e1` |
| MOS 模型 | `sky130_fd_pr__nfet_01v8`、`sky130_fd_pr__pfet_01v8` |
| 电阻 | `sky130_fd_pr__res_xhigh_po_0p35`，单只，W=0.35 µm、L=2 µm |
| 左侧 NMOS | W=4 µm、L=2 µm，二极管接法，源极接地 |
| 右侧 NMOS | W=16 µm、L=2 µm，源极接电阻到地，存在源极体偏置 |
| PMOS 镜像 | 两只均为 W=20 µm、L=1 µm |
| 电源 | 1.8 V |
| 温度 | 详细工作点为 −40、0、27、85、125 °C；电阻与主电流另做 −40 至 125 °C、1 °C 步长扫描 |
| 标称温度 | 所有网表显式 `.options tnom=27` |
| 饱和判据 | 四个核心 MOS 均满足 `abs(Vds) >= abs(Vdsat)`；这是模型内部工作区判据 |

电阻模型的 `rbody` 参数中，`rsheet=2000`，原始 `tc1=-1.47e-3`、`tc2=2.7e-6`。这两个系数只作用于主体电阻，整个二端器件还包含端部等串联部分，因此不能直接把 `rbody` 的系数当成完整二端电阻的归一化温度系数。

## 零温对照如何实现

`results/zero-tc-models.spice` 与 `results/zero-tc-model.diff` 含有修改后的 SkyWater PDK 模型代码，原始版权声明与 Apache License 2.0 声明均已保留，完整许可证见 `results/SKYWATER-LICENSE.txt`。

`run_experiments.py` 从本地 PDK 读取以下两个源文件：

- `cells/res_xhigh_po/sky130_fd_pr__res_xhigh_po_0p35.model.spice`
- `cells/res_xhigh_po/sky130_fd_pr__res_xhigh_po__base.model.spice`

脚本生成唯一命名的 `sky130_fd_pr__res_xhigh_po_0p35_zero`，只把 `rbody` 实例的 `tc1`、`tc2` 改为 `0.0`。尺寸、端部电阻、电压系数和其他寄生参数均保留。生成结果与差异分别保存在：

- `results/zero-tc-models.spice`
- `results/zero-tc-model.diff`

独立电阻测试在电阻两端固定 0.100 V，并用 `R=V/|I|` 计算阻值。零温组在全部扫描点的阻值均为 12014.948793 Ω，确认温度项覆盖有效。这里的“零温”不等于理想恒定电阻：电压相关项仍保留，主电路中电阻压降随工作点变化时，等效阻值仍可能有很小变化。

## 复现

准备 Linux 或 macOS 上的 ngspice-42、Python 3，以及上述 commit 的 SkyWater PDK。设置 `SKYWATER_PDK_ROOT` 指向包含 `libraries/sky130_fd_pr/latest` 的 PDK 根目录；默认值为 `/opt/skywater-pdk`。脚本会核对两个电阻模型源文件的 SHA-256；PDK 目录是 git 仓库时还会核对 `HEAD`，版本不匹配会停止。若使用不含 `.git` 的 PDK 快照，只要两个模型文件的哈希匹配，仍可复现，并在结果中把 commit 标为未由 git 验证。

```bash
cd experiments/bias-resistor-tempco-current-drift
export SKYWATER_PDK_ROOT=/path/to/skywater-pdk
python3 run_experiments.py
```

绘图使用 matplotlib，建议放在独立 Python 虚拟环境中：

```bash
python3 -m venv .venv
.venv/bin/pip install matplotlib
.venv/bin/python plot_results.py --results-dir results --output-dir figures
```

也可以使用：

```bash
make results
make plots PYTHON=.venv/bin/python
```

仿真只使用 Python 标准库。脚本会重新生成全部网表、逐点原始数据、ngspice 日志、CSV 和 `results/summary.json`。原始 `wrdata` 文件位于 `results/data/`，各温度工作区向量位于 `results/logs/` 与 `results/generated/`。归档网表保留了当次运行环境的模型 include 绝对路径；换到其他机器时应由脚本重新生成，不要直接把归档网表当作可独立搬迁的工程。

## 主要结果

27 °C 时两组阻值和工作点相同，右支路电流均为约 7.1474 µA，说明对照没有改变标称温度下的电路。

| 温度 (°C) | 完整模型 Iright (µA) | 零温对照 Iright (µA) | 完整模型 Vn (V) | 完整模型 Vs (mV) | 完整模型 Reff (kΩ) |
|---:|---:|---:|---:|---:|---:|
| −40 | 5.166 | 5.917 | 0.7300 | 68.61 | 13.279 |
| 0 | 6.292 | 6.643 | 0.7247 | 78.60 | 12.491 |
| 27 | 7.147 | 7.147 | 0.7237 | 85.88 | 12.015 |
| 85 | 9.261 | 8.288 | 0.7283 | 103.21 | 11.144 |
| 125 | 10.951 | 9.137 | 0.7367 | 116.79 | 10.665 |

完整模型的独立电阻从 −40 °C 的 13.279 kΩ 降到 125 °C 的 10.665 kΩ；以 27 °C 为基准，分别变化约 +10.52% 和 −11.24%。27 °C 附近的局部斜率约为 −16.80 Ω/°C，即约 −1398 ppm/°C。

即使把电阻温度项置零，右支路电流仍从 −40 °C 的 5.917 µA 增至 125 °C 的 9.137 µA。完整模型与零温模型的差值包含反馈、体效应、沟道长度调制和工作点迁移，不能解释成严格可加的“电阻贡献百分比”。

## 零态与启动边界

主测量只求取正常直流工作点，不包含启动管，也不做电源斜坡瞬态。另用理想电压源把 `n=0`、`p=1.8 V`、`s=0` 作为关断夹具，记录四个 MOS 的漏电流；125 °C 时最大 `|Id|` 约为 0.000213 µA。该夹具不是自洽直流解，也不证明上电一定能够离开零电流状态。

正常工作点全部通过上述饱和判据，但这不等于低电源电压或其他 PVT 条件下仍饱和。启动检测、零态预置和电源斜坡属于另一个问题，可参考同站的 β 倍增启动实验。

## 文件说明

- `run_experiments.py`：生成零温模型与全部网表，调用 ngspice 并整理数据。
- `plot_results.py`：由 CSV 生成 R(T)、I(T) 和固定电流 `ΔVgs(T)` 的 SVG。
- `results/resistor-r-t.csv`：独立电阻扫描、27 °C 归一化值。
- `results/loop-i-t.csv`：主环路 1 °C 扫描。
- `results/operating-points.csv`：五个温度的支路电流、节点电压与器件工作区数据。
- `results/fixed-current-vgs.csv`：固定电流、固定源极偏置下的 Vgs 诊断。
- `results/forced-off-zero-check.csv`：零态端子电位夹具下的关断漏电流。
- `results/summary.json`：环境、模型参数、派生指标和全部详细工作点。
- `results/environment.txt`：模拟器、PDK、操作系统和日期记录。
