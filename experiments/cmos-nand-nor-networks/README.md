# NAND2 与 NOR2 互补网络 ngspice 实验

本目录对应公众号文章《cmos-nand-nor-networks》的全部晶体管级仿真证据。
模型为教学用 Level-1 MOSFET（非任何晶圆厂 PDK 表征值）：

- VDD = 3.3 V，输出负载电容 CL = 1 pF（便于在纳秒尺度观察充放电过程）。
- NMOS：`.model NMOS NMOS(level=1 VTO=0.7 KP=200u)`，W = 4 µm，L = 1 µm。
- PMOS：`.model PMOS PMOS(level=1 VTO=-0.7 KP=80u)`，W = 8 µm，L = 1 µm（加宽 2 倍，尚未补平 KP 2.5 倍差距）。
- 输入 PWL 斜坡 0.2 ns，延迟按输入/输出 50% 阈值（1.65 V）交叉点测量。

## 电路拓扑

- NAND2（Y = ¬(A·B)）：上拉 MP1、MP2 并联到 VDD；下拉 MN1（上）与 MN2（下）串联到 GND，中点 `n_nand_mid`。
- NOR2（Y = ¬(A+B)）：上拉 MP3（接 A）、MP4（接 B）串联到 VDD，中点 `n_nor_ps`；下拉 MN3（接 A）、MN4（接 B）并联到 GND。

## 复现方法

需要 ngspice（实测版本 ngspice-47）与 Python 3（仅用标准库）：

```bash
python3 run.py
# 或单独运行：
ngspice -b nand_nor_tran.cir
ngspice -b nand_nor_op.cir
```

`run.py` 会生成清洗终端控制符后的 `.log`、原始瞬态波形 `nand_nor_tran.dat` 以及汇总 `results.json`。

## 文件清单

- `nand_nor_tran.cir` / `nand_nor_tran.log` / `nand_nor_tran.dat`：40 ns 瞬态仿真、`.measure` 延迟/电流/中点电压与波形数据。
- `nand_nor_op.cir` / `nand_nor_op.log`：4 组 (A,B) `.op` 直流工作点与电源电流。
- `run.py` / `run.sh`：一键运行与结果解析脚本。
- `results.json`：解析后的延迟、内部节点电压、电流与真值表核验结果。

## 关键实测结果

| 指标 | ngspice 实测值 |
|---|---|
| NAND2 t_pHL（A↑ 补全下拉串，trig 8.100 ns） | 1.29306 ns（targ 9.39306 ns） |
| NAND2 t_pLH（A↓ 只开单只 PMOS，trig 16.100 ns） | 0.830513 ns（targ 16.9305 ns） |
| NOR2 t_pLH（B↓ 接通双 PMOS 串，trig 14.100 ns） | 1.60673 ns（targ 15.7067 ns） |
| NOR2 t_pHL（B↑ 单只 NMOS 下拉，trig 24.100 ns） | 0.673891 ns（targ 24.7739 ns） |
| 10%–90% 下降/上升时间：NAND 下降 / NAND 上升 | 2.8619 ns / 1.7887 ns |
| 10%–90% 上升/下降时间：NOR 上升 / NOR 下降 | 3.57738 ns / 1.43097 ns |
| 50% 交叉瞬间中点电压：NAND `n_nand_mid` / NOR `n_nor_ps` | 0.64264 V / 2.65736 V |
| NOR2 仅 MP3 导通窗口（4.5–13.5 ns）Y_NOR 最大电压 | 1.59×10⁻⁹ V（保持低电平） |

4 组 `.op` 实测 V(Y_NAND) / V(Y_NOR)：

- 00：3.300 V / 3.300 V（符合 1 / 1）
- 01：3.300 V / 1.59×10⁻⁹ V（符合 1 / 0）
- 10：3.300 V / 4.10×10⁻⁹ V（符合 1 / 0）
- 11：6.37×10⁻⁹ V / 7.96×10⁻¹⁰ V（符合 0 / 0）

低电平的 nV 级残差与 pA 级静态电源电流来自 ngspice 默认 GMIN 数值电导，物理含义为静态无直流通路。
