# BJT 开关基极电阻、饱和工作点与关断过程

**对应教程**：https://geek-doc.cn/chip-design/beginner/bjt-switch-base-resistor-saturation.html （文章上线后生效）

这个实验用 ngspice 比较三档基极电阻：5.1 kΩ 和 10 kΩ 分别按强制 β = 10、20 选取，150 kΩ 作为基极驱动不足的对照。每组都跑直流工作点和脉冲瞬态，记录 Ib、Ic、Vbe、Vce、Vbc，以及开通和关断时间。

## 电路与模型

- NPN 发射极接地，VIN 经 Rb 接基极，集电极经 Rc = 1 kΩ 接 VCC = 5 V。
- 高电平 VIN = 3.3 V，低电平 0 V，输入源与 VCC 共地。
- 瞬态脉冲在 1 µs 上升，高电平持续 4 µs，上升、下降时间均为 10 ns，仿真到 8 µs。
- 温度为 27 °C，电阻取理想值。

晶体管使用下面的通用 QNPN 教学模型。参数用于在同一模型内比较基极驱动强弱，不对应 2N2222、S8050 等任何具体型号，也不是从厂商数据手册提取的模型。

```spice
.model QNPN NPN(IS=1e-14 BF=200 NF=1 VAF=100 IKF=50m
+ BR=4 NR=1 RB=10 RC=1 RE=0.1 CJE=8p VJE=0.75 MJE=0.33
+ CJC=4p VJC=0.75 MJC=0.33 TF=0.3n TR=100n)
```

## 复现

需要 Python 3 和 ngspice 47，`ngspice` 位于 PATH 中。

```bash
cd experiments/bjt-switch-base-resistor-saturation
python3 run_experiments.py
```

脚本只使用 Python 标准库，重新生成各案例的网表、日志、波形 CSV，以及 `results/design.csv`、`results/op_metrics.csv`、`results/switching_metrics.csv` 和 `results/metrics.json`。ASCII rawfile 解析后会删除体积较大的 `.raw` 文件。

需要绘制关断波形时，可在实验目录创建独立 Python 虚拟环境并安装 matplotlib：

```bash
python3 -m venv .venv
. .venv/bin/activate
python -m pip install matplotlib
python plot_results.py --output-dir results
```

Windows 下激活命令改为 `.venv\Scripts\activate`。

## 一阶设计

取 Vce(sat) = 0.1 V、Vbe(sat) = 0.8 V 作为初始估算值：

```text
Ic ≈ (5 V − 0.1 V) / 1 kΩ = 4.90 mA
Ib = Ic / 强制 β
Rb = (3.3 V − 0.8 V) / Ib
```

| 目标 | Ib 目标 | Rb 计算值 | 实取 |
|---|---:|---:|---:|
| 强制 β = 10 | 0.490 mA | 5102.0 Ω | 5.1 kΩ |
| 强制 β = 20 | 0.245 mA | 10204.1 Ω | 10 kΩ |

## 工作点结果

| Rb | Ib | Ic | Vbe | Vce | Vbc | Ic/Ib |
|---:|---:|---:|---:|---:|---:|---:|
| 5.1 kΩ | 0.5069 mA | 4.9565 mA | 0.7148 V | 0.0435 V | 0.6714 V | 9.78 |
| 10 kΩ | 0.2592 mA | 4.9426 mA | 0.7075 V | 0.0574 V | 0.6501 V | 19.07 |
| 150 kΩ | 0.0174 mA | 3.3020 mA | 0.6879 V | 1.6980 V | −1.0101 V | 189.62 |

前两档的 Vce 很低且 Vbc > 0，集电结正偏；150 kΩ 档的 Vbc < 0、Vce 明显升高，处于放大区，不能当作深度饱和开关使用。

## 开关时间定义与结果

导通稳态 Ic 取 4.4–4.8 µs 的平均值。

- `td_on`：VIN 上升 10% 到 Ic 上升至稳态值 10%。
- `tr_on`：Ic 从稳态值 10% 上升到 90%。
- `ts_storage`：VIN 下降 90% 到 Ic 下降至稳态值 90%。
- `tf_off`：Ic 从稳态值 90% 下降到 10%。
- `toff`：VIN 下降 90% 到 Ic 下降至稳态值 10%。

| Rb | td_on | tr_on | ts_storage | tf_off | toff | Ib 反向峰值 |
|---:|---:|---:|---:|---:|---:|---:|
| 5.1 kΩ | 20.3 ns | 26.4 ns | 556.9 ns | 92.1 ns | 648.9 ns | −0.1384 mA |
| 10 kΩ | 35.1 ns | 53.2 ns | 511.2 ns | 165.4 ns | 676.5 ns | −0.0703 mA |
| 150 kΩ | 430.6 ns | 1195.9 ns | 58.5 ns | 720.4 ns | 778.9 ns | −0.0046 mA |

在这个模型中，5.1 kΩ 的存储时间略长，但下降时间更短，因此完整关断时间反而略小于 10 kΩ。不能只用“基极电流越大，关断越慢”概括整个过程。

这些绝对时间只适用于上述模型、理想驱动和电阻负载。真实器件需要结合数据手册的测试条件、封装与 PCB 寄生、驱动内阻、温度和负载特性复核，不能把这里的数值当作具体型号的标称指标。
