# 电流镜 Vds 系统误差与输出摆幅实验

**对应教程**：https://geek-doc.cn/chip-design/intermediate/current-mirror-vds-systematic-error.html

用固定版本的 Sky130 NMOS 模型测量 1:1 电流镜在两侧漏源电压不等时的确定性镜像误差，并比较普通两管镜像与标准自偏置 cascode。实验把三个容易混淆的量分开：

1. 相同 Vgs、不同 Vds1/Vds2 造成的电流比变化；
2. 二极管输入、固定 50 µA 参考电流时，输出电压摆幅造成的 `Iout/Iref` 误差；
3. 模型 `vds >= vdsat` 的工作区边界与 ±1% 误差窗口的交集。

这里研究的是同模型、同尺寸下的确定性电压效应，不包含随机失配、版图梯度、应力、封装寄生或硅片测试噪声。

## 固定条件

| 项目 | 值 |
|---|---|
| 器件 | `sky130_fd_pr__nfet_01v8`，W = 10 µm，L = 1 µm |
| 模型 | Sky130 `models/corners/tt.spice`，TT，27 °C，`scale=1e-6` |
| PDK 提交 | `7198cf647113f56041e02abf3eb623692820c5e1` |
| 仿真器 | ngspice-42，`geek-eda:analog` 镜像；运行前核对 `/opt/eda-golden-analog.lock` |
| 参考电流 | 闭合输入支路 Iref = 50 µA |
| 电源与输出范围 | VDD = 1.8 V；输出端电压 0 → 1.8 V，步长 1 mV |
| 普通镜公共栅压 | 二极管输入在 50 µA 下解得 Vgs = 0.766023919 V |
| cascode 栅压 | 下管栅极 0.766023914 V，上管栅极 1.680140673 V（50 µA 工作点） |
| Rout 主窗口 | Vout = 1.3–1.5 V，201 点最小二乘 |
| Rout 复核窗口 | Vout = 1.2–1.8 V，601 点最小二乘 |
| 运行日期 | 2026-12-22（容器时区设为 Asia/Shanghai） |

普通镜独立扫描时，两管源极接地、栅极共同接固定 Vgs，Vds1 与 Vds2 由独立电压源强制。Vds1 取 0.4–1.8 V、步长 0.1 V，并额外加入约 0.766024 V 的二极管工作点；每个 Vds1 下扫描 Vds2 = 0–1.8 V。误差定义为：

```text
error_pct = (I2 / I1 - 1) × 100%
```

闭合输出扫描的误差定义为：

```text
error_pct = (Iout / 50 µA - 1) × 100%
```

cascode 独立扫描使用相同的固定栅压方法，但 `vd1/vd2` 是两条完整 cascode 支路的漏极对地电压，不是某一只管子的 Vds；内部源极节点 x/y 由直流工作点求解。

饱和边界直接读取 ngspice 内部器件向量 `vds` 与 `vdsat`，以全部相关晶体管满足 `vds >= vdsat` 为准。它是该模型对工作区的判定，不应被当成与工艺、偏置无关的精确物理常数。

## 复现

需要 Docker 镜像 `geek-eda:analog`，或本机已有 ngspice-42 和相同路径的 Sky130 模型。

```bash
cd experiments/current-mirror-vds-systematic-error
make run
```

`make run` 调用 `run.sh`：有 ngspice-42 时直接运行，否则启动独占容器 `current-mirror-vds-systematic-error`。也可以显式执行：

```bash
docker run --rm \
  --name current-mirror-vds-systematic-error \
  -e TZ=Asia/Shanghai \
  -v "$PWD:/work" -w /work \
  geek-eda:analog \
  bash -lc 'python3 run_experiments.py'
```

完整终端输出可保存为日志：

```bash
make run 2>&1 | tee results/run1.log
```

脚本会核对 ngspice 版本、lock 中的 PDK 提交以及模型树 HEAD，生成逐次网表并调用 ngspice，最后写出 CSV、JSON 和断言结果。所有计算只使用 Python 标准库。

绘图需要 matplotlib：

```bash
python3 -m venv .venv
. .venv/bin/activate
pip install matplotlib
make plot
```

默认生成 `current-mirror-vds-ratio-sweep.svg`，可用 `python3 plot_results.py --output /path/to/chart.svg` 指定位置。

## 主要结果

### 1. 固定 Vgs 时，Vds 不等直接改变电流比

以下数值来自 `results/selected_vds_error_matrix.csv`。列是输入侧 Vds1，行是输出侧 Vds2，单位为 %。

| Vds2 (V) | Vds1=0.6 | Vds1=0.8 | Vds1=1.0 | Vds1=1.2 | Vds1=1.4 |
|---:|---:|---:|---:|---:|---:|
| 0.4 | −1.948 | −3.283 | −4.376 | −5.335 | −6.208 |
| 0.6 | 0.000 | −1.362 | −2.476 | −3.454 | −4.345 |
| 0.8 | 1.381 | 0.000 | −1.129 | −2.121 | −3.024 |
| 1.0 | 2.539 | 1.142 | 0.000 | −1.003 | −1.916 |
| 1.2 | 3.578 | 2.167 | 1.013 | 0.000 | −0.923 |
| 1.4 | 4.543 | 3.119 | 1.954 | 0.932 | 0.000 |
| 1.6 | 5.462 | 4.025 | 2.850 | 1.819 | 0.879 |

对角线的 0 对应两侧 Vds 相等。固定 Vds1 = 1.4 V，在 1.3–1.5 V 附近取割线，输出侧灵敏度约为 **+4.490 %/V**；固定 Vds2 = 1.4 V 时，输入侧灵敏度约为 **−4.491 %/V**。两者符号相反，因此一阶近似可写成：

```text
ε ≈ (gds / I) × (Vds2 − Vds1)
```

该系数随工作点变化，不能把 4.49 %/V 当成所有 Vds、所有沟道长度下的常数。

### 2. 闭合二极管输入后的输出误差

| Vout (V) | 普通镜 Iout (µA) | 普通镜误差 | cascode Iout (µA) | cascode 误差 |
|---:|---:|---:|---:|---:|
| 0.6 | 49.423367 | −1.1533% | 49.233622 | −1.5328% |
| 0.8 | 50.105970 | +0.2119% | 49.797783 | −0.4044% |
| 1.0 | 50.678336 | +1.3567% | 49.976831 | −0.0463% |
| 1.2 | 51.191643 | +2.3833% | 49.989912 | −0.0202% |
| 1.4 | 51.668531 | +3.3371% | 49.995020 | −0.0100% |
| 1.6 | 52.122673 | +4.2453% | 49.998708 | −0.0026% |
| 1.8 | 52.567091 | +5.1342% | 50.001806 | +0.0036% |

普通镜输入二极管把 Vds1 钳在约 0.766 V。Vout 升高时，输出管的 Vds2 增加，误差从负变正，并在 Vout ≈ Vds1 时过零。cascode 的输入支路总电压约为 1.680 V，因此零误差点也移到 1.680 V 附近；这不是说它在所有低输出电压下都更准确。

### 3. Rout、误差窗口与饱和边界

| 指标 | 普通镜 | 标准自偏置 cascode |
|---|---:|---:|
| Rout，1.3–1.5 V 拟合 | 431.221 kΩ，R²=0.9999595 | 47.713 MΩ，R²=0.9984306 |
| Rout，1.2–1.8 V 复核 | 438.105 kΩ | 52.210 MΩ |
| −1% 下边界 | 0.620142 V | 0.680353 V |
| +1% 上边界 | 0.934862 V | 1.8 V 内未出现 |
| 零误差输出电压 | 0.766024 V | 1.680141 V |
| 全部管子 `vds>=vdsat` 的最低 Vout | 0.175853 V（报告为 0.1759 V） | 0.949377 V（报告为 0.9494 V） |
| 饱和且满足 ±1% 的交集 | 约 0.620–0.935 V | 约 0.949–1.8 V；1.8 V 是观察上限 |

普通镜的 ±1% 区间已经高于其饱和下限，所以合并后仍是约 0.620–0.935 V。cascode 虽然在 0.680 V 附近就越过 −1% 线，但此时上方输出管尚未满足模型的饱和判据；必须把最低可用输出提高到约 0.949 V。该边界由 M4 决定：在 Vout = 0.949377 V 时，M4 的 Vds = 0.194530 V、Vdsat = 0.194527 V，而 M2 的 Vds 约为 0.754847 V。

1.3–1.5 V 主窗口内，cascode 的提取 Rout 是普通镜的 **110.646 倍**。宽窗口下两者分别约为 52.210 MΩ 与 438.105 kΩ；cascode 的宽窗口拟合 R² 为 0.99034，说明其输出电流仍有可见曲率，不能把单一直线外推到整个输出范围。

### 4. 输出摆幅转化为电流变化

在 1.2 → 1.7 V 的同一输出电压变化下：

| 结构 | Iout 变化 | 误差变化 |
|---|---:|---:|
| 普通镜 | 51.191643 → 52.345152 µA，ΔIout = 1.153508 µA | +2.3833% → +4.6903%，增加 2.3070 个百分点 |
| cascode | 49.989912 → 50.000309 µA，ΔIout = 0.010396 µA | −0.0202% → +0.0006%，增加 0.0208 个百分点 |

两者 ΔIout 相差约 111 倍。这个比较只针对上述 50 µA 偏置、尺寸和电压区间，不能直接当成所有电流镜的固定改善比例。

### 5. cascode 固定栅压独立支路扫描

在 Vb = 0.766023914 V、Vt = 1.680140673 V 下，两条 cascode 支路的总电压 Vd1/Vd2 可独立变化。Vd1 = Vd2 = 1.6 V 时比例回到 1:1。1.5–1.7 V 的局部割线灵敏度为：

```text
d(error)/dVd2 ≈ +0.033425 %/V
d(error)/dVd1 ≈ −0.033426 %/V
```

与普通镜在 1.4 V 附近约 4.49 %/V 的输出侧灵敏度相比，cascode 对整条支路端电压差的一阶敏感度低两个数量级。这里的 Vd2 是 cascode 输出端对地总电压，不能与普通镜单个输出管的 Vds 混为一谈。

## 结果边界

- 只覆盖 TT、27 °C、W = 10 µm、L = 1 µm、Iref = 50 µA 和 0–1.8 V；换沟道长度、过驱动、温度或工艺角后，gds、Vdsat 与合规窗口都会改变。
- 不做 CLM 与 DIBL 的机制分解；本文的 gds 是模型输出曲线的总斜率。
- 不含随机失配、版图梯度、应力、漏电、自热和寄生电容，也不评估高频或瞬态建立过程。
- 使用标准自偏置 cascode，不涉及低压 wide-swing cascode 的偏置生成与额外裕量优化。
- ±1% 是本实验选定的误差阈值，不是通用设计规范；0.949 V 是该模型和偏置下的饱和边界，不保证其他工艺或温度下仍相同。

## 文件说明

- `run_experiments.py`：生成网表、调用 ngspice、提取电流/工作点、拟合 Rout、插值误差边界并执行一致性断言。
- `plot_results.py`：读取真实 CSV，绘制独立 Vds 扫描与闭合输出误差曲线。
- `Makefile`、`run.sh`：本地或容器内复现入口。
- `results/metrics.json`：全部关键工作点、拟合参数、边界、摆幅和灵敏度。
- `results/selected_vds_error_matrix.csv`：普通镜独立 Vds 误差矩阵。
- `results/cascode-selected-branch-error.csv`：cascode 独立支路扫描选点。
- `results/simple-output.csv`、`results/cascode-output.csv`：1 mV 步长的完整闭合输出曲线。
- `results/selected_output_errors.csv`：正文引用的输出电压选点。
- `results/model-lock.txt`：运行时读取的模型锁定信息。
- `results/run1.log`：一次完整运行的终端输出。
- `results/generated/grid-vds1-1p4000.cir`、`cascode-grid-vd1-1p6000.cir`、`simple-output-sweep.cir`、`cascode-output-sweep.cir`：四份代表性实际网表，分别对应普通镜独立双支路、cascode 独立双支路和两种闭合输出扫描。
- `results/error_grid.csv`、`results/cascode_error_grid.csv` 及 `results/data/`、`results/logs/`、其余 `results/generated/`：完整密集网格、原始数据、日志和逐次网表，可由脚本重建，不纳入版本控制。
