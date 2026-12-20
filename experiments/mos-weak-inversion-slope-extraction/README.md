# MOS 亚阈值斜率提取（Sky130 ngspice 实测）

**对应教程**：https://geek-doc.cn/chip-design/intermediate/mos-weak-inversion-slope-extraction.html

固定同一只 Sky130 NMOS 管，做一次 1 mV 步长的 `Vgs` 直流扫描，从真实 `.dc` 输出拟合 `log10(Id)`–`Vgs`，提取亚阈值摆幅（subthreshold swing，S，单位 mV/dec），再用 7 个拟合窗口和 6 个逐数量级滑窗回答一个问题：**什么时候可以把 S 当成一个常数，什么时候不能。**

> 这是固定版本工艺模型上的电路仿真，不是硅片实测，也不对应任何具体封装器件。模型为 Sky130 官方 `sky130_fd_pr__nfet_01v8`（TT 角），只有 BSIM 紧凑模型自带的效应；不含失配、自热、封装寄生和晶圆测试噪声。

## 固定条件

| 项目 | 值 |
|---|---|
| 器件 | `sky130_fd_pr__nfet_01v8`，W = 10 µm，L = 1 µm（单指） |
| 模型来源 | `skywater-pdk` 提交 `7198cf647113f56041e02abf3eb623692820c5e1`，`models/corners/tt.spice` |
| 仿真器 | `geek-eda:analog` 镜像内 ngspice-42（lock 记录 open_pdks 1.0.99） |
| 温度 | 27 °C（300.15 K） |
| 偏置 | Vds = 0.1 V，Vbs = 0 V（源与体同电位） |
| 扫描 | Vgs 0 → 0.9 V，步长 1 mV，共 901 点 |
| 定义 | 漏极电流取 `-i(Vd)`，只保留正值；S = dVgs / dlog10(Id) |

热力学下限用 S_ideal = ln(10) · kT/q 计算，300.15 K 时为 **59.56 mV/dec**；有效因子 n_eff = S / S_ideal。

## 复现

需要 Docker 镜像 `geek-eda:analog`（内含 ngspice-42 与锁定的 Sky130 模型）。提取只用 Python 标准库：

```bash
cd experiments/mos-weak-inversion-slope-extraction
docker run --rm -v "$PWD:/work" -w /work geek-eda:analog \
  bash -lc 'python3 run_experiments.py | tee results/run1.log'
```

绘图需要 matplotlib（本机 venv）：

```bash
python3 plot_results.py --output weak-inversion-slope.svg
```

脚本读取 `results/vgs_sweep.dat` 与 `results/metrics.json`。`.dat` 是 ngspice `wrdata` 文本输出，可由网表重建，不纳入版本控制；`results/dc.log` 是 `ngspice -b weak-inversion.cir -o results/dc.log` 的原始日志。

## 实测结果

### 1. 七个预设拟合窗口

| 窗口 | Id 区间 | 点数 | Vgs 范围 (V) | S (mV/dec) | n_eff | R² | 最大残差 (dex) | 折合 Vgs 误差 (mV) |
|---|---|---:|---|---:|---:|---:|---:|---:|
| A | 1e-11–1e-9 A | 170 | 0.099–0.268 | 84.95 | 1.426 | 0.9999996 | 0.0011 | 0.09 |
| B | 1e-10–1e-8 A | 171 | 0.184–0.354 | 85.56 | 1.437 | 0.9999876 | 0.0055 | 0.47 |
| C | 1e-9–1e-7 A | 176 | 0.269–0.444 | 87.70 | 1.472 | 0.9999049 | 0.0143 | 1.25 |
| D | 1e-8–1e-6 A | 186 | 0.355–0.540 | 92.64 | 1.556 | 0.9996629 | 0.0246 | 2.27 |
| E | 1e-7–1e-5 A | 211 | 0.445–0.655 | 104.19 | 1.749 | 0.9976546 | 0.0778 | 8.11 |
| F | 1e-11–1e-6 A | 442 | 0.099–0.540 | 87.58 | 1.471 | 0.9996062 | 0.0847 | 7.42 |
| G | 1e-10–1e-5 A | 472 | 0.184–0.655 | 92.54 | 1.554 | 0.9979161 | 0.2076 | 19.21 |

注：残差单位 dex 即 1 个数量级（十进制）；折合 Vgs 误差 = 最大残差 × S。

### 2. 逐数量级滑窗（1 个数量级/窗）

| Id 窗口 | 中心 log10(Id/A) | S (mV/dec) | n_eff | R² |
|---|---:|---:|---:|---:|
| 1e-11–1e-10 A | −10.5 | 84.96 | 1.426 | 0.999999 |
| 1e-10–1e-9 A | −9.5 | 85.05 | 1.428 | 0.999999 |
| 1e-9–1e-8 A | −8.5 | 86.19 | 1.447 | 0.999992 |
| 1e-8–1e-7 A | −7.5 | 89.45 | 1.502 | 0.999950 |
| 1e-7–1e-6 A | −6.5 | 96.03 | 1.612 | 0.999883 |
| 1e-6–1e-5 A | −5.5 | 114.47 | 1.922 | 0.997811 |

### 3. 用窗口 B 的单一 S 外推

- 外推到 Id = 1e-11 A：实际 Vgs = 0.0985 V，常数 S 预测 0.0976 V，误差 −0.9 mV（该点距窗口 B 下界不远，且 Id 仍在纯指数段）。
- 外推到 Id = 1e-5 A：实际 Vgs = 0.6556 V，常数 S 预测 0.6109 V，误差 **−44.6 mV**。
- 固定 Vgs 反推 Id：Vgs = 0.45 V 时高估 1.14 倍，0.55 V 时 1.56 倍，0.60 V 时 **2.03 倍**。

## 结论边界

- 在 1e-11–1e-8 A 的深弱反型段，S 稳定在约 85 mV/dec（n_eff ≈ 1.43），单个数量级窗口内线性度很高。
- 电流超过约 1e-8 A 后，S 从 89.45 递增到 114.47 mV/dec；此时器件已进入弱反型向强反型过渡区，扩散与漂移电流共同贡献，曲线斜率不再由 n·kT/q 单独决定。把它当常数外推，在 1e-5 A 处会产生约 45 mV 的栅压误差或 2 倍的电流误差。
- S 不是只由工艺决定的常数：它随电流水平、Vds、Vsb、温度变化。本实验只固定扫了一条 Vgs 曲线；Vds 与 Vsb 的影响见相邻实验 `mos-body-effect-threshold-bias`。
- 亚阈值摆幅只能说明跨过 1 个数量级需要多少栅压，不能单独推出界面态密度、迁移率或阈值电压；这些需要额外参数与测试。

## 文件

- `weak-inversion.cir`：固定偏置与扫描设置的 ngspice 网表。
- `run_experiments.py`：调用 ngspice、解析 `wrdata` 输出、拟合窗口与外推误差。
- `plot_results.py`：绘制半对数转移特性与局部 S 曲线。
- `results/metrics.csv`、`results/sliding.csv`、`results/metrics.json`：可追溯的汇总数据。
- `results/run1.log`：一次完整运行的终端日志；`results/dc.log`：ngspice 原始日志。
