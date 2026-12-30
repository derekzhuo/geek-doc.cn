# LDO 稳压反馈环路：负载瞬态、线性调整与环路裕度的 ngspice 复现

配套文章：[LDO 负载一跳 49 mA，输出为何先掉 42 mV 再拉回来：环路动态实测](https://geek-doc.cn/circuit/power/ldo-regulation-loop-basic.html)

本实验用一个自包含的 ngspice 教学模型复现 LDO（Low Dropout Regulator，低压差线性稳压器）负反馈环路的动态行为：负载电流 1 mA → 50 mA 阶跃时输出先跌落、误差放大器驱动调整管增流、输出回到新稳态；再给出 Vin 阶跃的线性调整结果与交流环路增益/相位裕度。压差与功耗核算另见站内 LDO 功耗计算器，本文只处理环路动态。

## 模型与条件

不依赖外部工艺模型文件，网表自带 LEVEL=1 教学模型，任何装了 ngspice 的机器可直接跑。固定条件：`TEMP = TNOM = 27 ℃`，`reltol=1e-6`、`abstol=1e-12`、`vntol=1e-7`、`itl1=200`。

| 单元 | 参数 |
|---|---|
| 调整管 MP1 | PMOS `LEVEL=1 VTO=-0.7 KP=1m PHI=0.7 LAMBDA=0.02`，`W=100 µm L=1 µm`（β = KP·W/L = 0.1 A/V²），源极与衬底均接 Vin |
| 误差放大器 | 线性受控源 `A0=100`（`EAMP vea 0 vfb vref 100`）+ 栅偏置 `VBIAS=4.15 V` + 输出电阻 `Rea=10 kΩ` + 栅电容 `Cgate=600 pF`；EA 极点 `1/(2π·Rea·Cgate)=26.53 kHz` |
| 反馈分压 | `R1=16.4 kΩ`（Vout→Vfb），`R2=10 kΩ`（Vfb→GND），反馈系数 `β=R2/(R1+R2)=0.378788`，基准 `Vref=1.25 V`，目标 `Vout=3.3 V` |
| 输出网络 | `Cout=4.7 µF`，串联 `ESR=0.2 Ω`（零点 `169.31 kHz`）；负载由跨导源 `GLOAD=1 S` 施加，控制电压 1 mV = 1 mA |
| 瞬态初值 | `Cout ic=3.3 V`、`Cgate ic=4.15 V`，配 `.tran ... uic`，从 1 mA 平衡点起步（避免高增益理想受控源从 0 V 起步的伪直流解） |

这是**教学模型**，不是某颗商用 LDO 的宏模型或实测数据：调整管的 KP、EA 增益/偏置与栅电容均为便于看清因果链而设，PMOS 衬底固定接 Vin（共源高边连接）。

## 复现命令

```bash
cd experiments/ldo-regulation-loop-basic
make            # 或 make results：跑全部 4 个网表 + analyze.py
make summary    # 打印 results/run1.log
make clean      # 清除 results/ 下的日志与 CSV
```

也可单独跑 `ngspice -b ldo-load-step.cir`。原始输出在 `results/<网表名>.log`，`analyze.py` 从 `wrdata` 生成的逐点 CSV 提取指标，写到 `results/run1.log`、`results/metrics.csv`、`results/load-step-tidy.csv` 与 `results/ac-loop.csv`；不依赖第三方 Python 包。

## 网表说明

| 网表 | 电路与扫法 |
|---|---|
| `ldo-load-step.cir` | `Vin=5.0 V`，`Iload` 在 20 µs 从 1 mA 跳到 50 mA（100 ns 边沿），220 µs 跳回 1 mA；瞬态 0~300 µs，步长 0.1 µs |
| `ldo-line-step.cir` | 固定 `Iload=10 mA`，`Vin` 在 20 µs 从 4.5 V 跳到 5.5 V；瞬态 0~300 µs |
| `ldo-ac-light.cir` | 1 mA 直流偏置下在误差放大器输入串联 `VTEST` 断环，AC 0.1 Hz~10 MHz，返回比 `T = -v(vfb)/v(ea_in)` |
| `ldo-ac-heavy.cir` | 同上，50 mA 直流偏置 |

## 实测结果（ngspice-47，摘自 `results/run1.log`）

### ① 负载阶跃 1 mA → 50 mA

| 量 | 实测值 |
|---|---|
| `Vout` @1 mA（19.9 µs） | 3.300070 V，`Vfb−Vref` = +0.030 mV，`Vg` = 4.152490 V |
| `Vout_min`（25.105 µs，阶跃后 5.105 µs） | 3.258060 V，跌落 42.010 mV（−1.2730%） |
| `Vout` @50 mA（200 µs） | 3.277970 V，`Vfb−Vref` = −8.340 mV，`Vg` = 3.315570 V |
| 负载调整率 | −22.100 mV（相对 1 mA 值 −0.6697%） |
| 恢复时间（进入 50 mA 稳态 ±1 mV 内） | 阶跃后 18.80 µs |
| 卸载（220 µs）过冲峰值 | 3.310000 V（227.403 µs），比 3.300040 V 稳态高 +9.960 mV |

慢速环路里最容易看错的一点：恢复之后 `Vfb` 并不等于 `Vref`，50 mA 时差 −8.340 mV；误差放大器正是靠这点偏差把栅压从 4.152 V 拉到 3.316 V（栅源电压多 0.836 V），让 PMOS 多供出 49 mA。把 `Vfb = Vref` 当成稳压条件就会得出「调整管电流不变」的错误结论。

### ② 线性调整 Vin 4.5 V → 5.5 V @10 mA

| 量 | 实测值 |
|---|---|
| `Vout` @4.5 V | 3.279010 V，`Vfb−Vref` = −7.950 mV |
| `Vout` @5.5 V | 3.305530 V，`Vfb−Vref` = +2.100 mV，`Vg` = 4.359560 V |
| 线性调整率 | 26.520 mV / 1.000 V（26.520 mV/V，0.8088%/V） |
| 上跳瞬态峰值 | 3.327420 V（24.438 µs，比 4.5 V 时高 +48.410 mV） |

Vin 抬高会让 PMOS 的 |Vgs| 随源极一起增大，若栅压不动、输出会先冲高；误差放大器把 `Vg` 从约 3.353 V 抬到 4.360 V 才把增流压回去，恢复时留下 +2.100 mV 的 `Vfb−Vref`。

### ③ 交流环路增益与极点

| 直流负载 | DC 环路增益 | 交越频率 | 相位裕度 |
|---:|---:|---:|---:|
| 1 mA | 79.71 dB（9675.8） | 16.649 kHz | 63.51° |
| 50 mA | 71.67 dB（3830.6） | 57.657 kHz | 43.56° |

输出极点随负载上移：`rds ≈ 1/(λ·Iload)`，与 `R1+R2=26.4 kΩ` 并联后配 `Cout=4.7 µF` 得 `f_pout ≈ 1.96 Hz`（1 mA）、`8.06 Hz`（10 mA）、`35.15 Hz`（50 mA）。重载下 `rds` 变小、输出极点抬高、环路交越频率随之升高，相位裕度从 63.51° 降到 43.56°，这正是负载阶跃后能看到轻微振铃、而轻载释放后过冲收敛较慢的原因。EA 极点 26.53 kHz 与 ESR 零点 169.31 kHz 共同决定交越附近的相位形状。

## 边界

- LEVEL=1 模型不含阈值温漂、栅氧击穿、体二极管与自热；27 ℃ 单点结果不能外推到 −40~125 ℃ 或商用器件的压差/热限制。
- 误差放大器用线性受控源加固定偏置近似，未建差分对非线性、压摆率限制与电源抑制；轻载释放后长尾收敛由理想 EA 与 1.96 Hz 输出极点决定。
- `GLOAD` 为理想压控电流源，不含实际负载的阻性小信号电导、导线电感与封装寄生；实际板级瞬态还要叠加 ESR/ESL 与走线阻抗。
