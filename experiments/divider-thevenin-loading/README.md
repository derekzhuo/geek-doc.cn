# 分压网络的戴维南等效与负载跌落（ngspice 直流工作点）

配套主站文章：[分压网络带载跌落：戴维南等效内阻怎么预估误差](/circuit/analog/divider-thevenin-loading.md)

## 电路与参数

理想电压源 `VIN = 5 V`，两组分压网络各自独立接到同一电源，输出节点对地带不同负载 `RL`：

| 组别 | 上臂 `R1` | 下臂 `R2` | 开路 `Vth` | 等效内阻 `Rth = R1 || R2` |
|---|---:|---:|---:|---:|
| S（对称） | 10 kΩ | 10 kΩ | 2.5 V | 5 kΩ |
| A（不对称） | 30 kΩ | 10 kΩ | 1.25 V | 7.5 kΩ |

每组各跑开路、`RL = 100 kΩ`、`RL = 10 kΩ` 三个直流工作点，共 6 组。线性电阻模型，TEMP = TNOM = 27 ℃。

## 复现

需要 ngspice（实测版本 ngspice-47）与 python3：

```bash
cd experiments/divider-thevenin-loading
make results
make clean   # 删除生成物后重跑
```

- `divider-thevenin.cir`：单个网表含 6 条独立分压支路，`.control` 内 `set numdgt=12` 后打印 12 位有效数字的节点电压与电阻电流。
- `results/run.log`：ngspice 原始输出，包含全部节点电压与若干电阻电流。
- `analyze.py`：从 `results/run.log` 提取节点电压，按 `Vth = Vin·R2/(R1+R2)`、`Rth = R1·R2/(R1+R2)`、`Vpred = Vth·RL/(Rth+RL)` 计算预测值、相对空载的跌落百分数和预测对仿真的偏差。
- `results/compare.csv`：逐组对照表。`pred_vs_sim_pct` 为 1e-11% 量级，差异仅来自 12 位有效数字的截断。
