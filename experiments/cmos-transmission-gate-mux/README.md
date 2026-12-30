# CMOS 传输门多路选择：满摆幅、Ron 共模起伏与 2:1 MUX 的 ngspice 复现

配套文章：[CMOS 传输门多路选择：为什么能传满 3.3 V，Ron 却又随共模起伏](https://geek-doc.cn/circuit/digital/cmos-transmission-gate-mux.html)

本实验用 ngspice 复现三件事：单 NMOS（N 型金属氧化物半导体场效应晶体管）传输管与 CMOS 互补传输门（Transmission Gate，TG）在传 1、传 0 时的电平差异；互补传输门的导通电阻 Ron 随共模电压 Vcm 从 0 扫到 VDD 的起伏规律；2:1 传输门多路选择器（Multiplexer，MUX）在 sel 切换与输入翻转时的输出波形，并与静态 CMOS 门级 MUX 对照。

## 模型与条件

四个网表均自带 LEVEL=1 教学模型，不依赖任何外部工艺文件：

| 参数 | NMOS | PMOS |
|---|---|---|
| 模型级别 | LEVEL=1 | LEVEL=1 |
| 零偏阈值 VTO | 0.7 V | −0.7 V |
| 跨导参数 KP | 120 µA/V² | 60 µA/V² |
| 体效应系数 GAMMA | 0.4 V^0.5 | 0.4 V^0.5 |
| 表面势 PHI | 0.7 V | 0.7 V |
| 沟道长度调制 LAMBDA | 0.02 V⁻¹ | 0.02 V⁻¹ |
| 宽长比 W/L | 10 µm / 1 µm | 20 µm / 1 µm（与 NMOS 取相同 β） |

公共条件：VDD = 3.3 V（由独立电压源 `Vsup` 驱动），温度 27 ℃，`reltol=1e-6`、`abstol=1e-12`、`vntol=1e-7`。瞬态负载电容 CL = 1 pF；直流传输特性（VTC）负载 10 MΩ；Ron 扫描在 Vcm 两侧各加 2 mV 差分（ΔV = 4 mV）。NMOS 体端接 0 V，PMOS 体端接 VDD。门级对照 MUX 用同一套模型搭反相器与三个 NAND2，内部节点各带 10 fF 简化电容，输出同样挂 1 pF。

## 复现命令

```bash
cd experiments/cmos-transmission-gate-mux
make run         # 跑全部 4 个网表，生成 results/*.log、*.csv、ron-summary.txt 与汇总 run1.log
make summary     # 只打印 results/run1.log
make clean       # 删除 results 下的日志与 CSV
```

也可以单独跑：`ngspice -b tg-ron-sweep.cir`。每份原始输出保存在 `results/<网表名>.log`，`results/run1.log` 是从原始输出中抽取的实测行，`results/ron-summary.txt` 由 `results/tg-ron-sweep.csv` 直接统计最大值与最小值。

## 网表说明

| 网表 | 电路与扫法 |
|---|---|
| `pass-level.cir` | 单 NMOS 与互补 TG 各跑传 1、传 0 瞬态（2 µs，1 pF 负载），记录 50 ns 与 1990 ns 输出 |
| `pass-vtc.cir` | 单 NMOS 与 TG 的直流 VTC：Vin 0→3.3 V，传 1 支路 10 MΩ 下拉、传 0 支路 10 MΩ 上拉；Vin = 0 处读 VOL，Vin = 3.3 V 处读 VOH |
| `tg-ron-sweep.cir` | Vcm 0.002→3.292 V（330 点，步长 0.01 V），Va = Vcm + 2 mV、Vb = Vcm − 2 mV，分别测 TG、单 NMOS、单 PMOS 的 Ron = 0.004 / I |
| `tg-mux-tran.cir` | 2:1 TG MUX 与 14 管静态 CMOS 门级 MUX 同输入同负载瞬态（600 ns）：100 ns D0↑、200 ns sel↑、300 ns D1↑、400 ns sel↓、500 ns D0↑、550 ns 未选通道 D1↓ |

## 实测结果（ngspice-47，摘自 results/run1.log）

| 量 | 实测值 | 含义 |
|---|---|---|
| `voh_nmos_tran` / `voh_nmos_dc` | 2.24723 V / 2.230801 V | 单 NMOS 传 1：瞬态 1990 ns / 直流 10 MΩ 负载平台，损失 1.069199 V |
| `vol_nmos_tran` / `vol_50ns` | 7.32e−313 V / 3.76e−86 V ≈ 0 | 单 NMOS 传 0 贴住地轨 |
| `voh_tg_tran` / `voh_tg_dc` | 3.30000 V / 3.299894 V | TG 传 1 贴住 VDD，直流仅差 0.106 mV |
| `vol_tg_tran` / `vol_tg_dc` | 1.06090e−9 V / 1.057688e−4 V | TG 传 0 瞬态贴地；直流 1.06e−4 V 是 0.33 µA 上拉电流在约 320 Ω Ron 上的压降，不是阈值损失 |
| `ron_tg_min` | 320.734 Ω @ Vcm = 0.002 V | 低共模端 NMOS 强导通（Vcm = 3.292 V 时 321.654 Ω，由 PMOS 承担） |
| `ron_tg_max` | 620.233 Ω @ Vcm = 1.652 V | 中段两管都退出强线性区，最大值约为最小值的 1.9338 倍 |
| `vtg_210ns` / `vtg_410ns` | 2.12196e−9 V / 2.12196e−9 V | sel 两次切换后输出均落到 0 V，无阈值损失 |
| `vtg_310ns` / `vtg_510ns` / `vtg_560ns` | 3.30000 V | 输入翻转满幅跟随；未选通道 D1 在 550 ns 翻转时输出不受影响 |
| `tsel_up_tg` / `tsel_dn_tg` | 0.920 ns / 0.917 ns | TG MUX 在 50% sel 到 10% 输出的延迟（1.65 V → 0.33 V，1 pF 负载） |
| `tsel_up_g` / `tsel_dn_g` | 2.156 ns / 2.173 ns | 14 管门级 MUX 在同条件下的延迟，约为 TG 的 2.3 倍 |

## 关于数值的边界

- 这是 LEVEL=1 教学模型的 SPICE 仿真，不是硅片实测。真实工艺的阈值、体效应系数、短沟道效应与温度角会改变具体数值，但「单 NMOS 传 1 掉阈值、TG 满摆幅、TG Ron 在中间共模出现峰值」的规律不变。
- Ron 扫描采用 4 mV 小差分，单管在弱导通区电流小到 pA 量级时计算出的欧姆值会失去物理意义（CSV 中可见 1e9 Ω 量级甚至负数，是数值残差），读单管曲线时应只看其强导通区间；TG 并联结果在所有 Vcm 均有明确物理意义。
- 门级 MUX 对照为简化静态 CMOS 实现（内部节点仅 10 fF），只用于说明「少一级逻辑门」带来的速度差，不代表任何标准单元库的实际延迟。
- 实际选通还要检查 EN / ENB 互补性：两管同开会造成直流直通，两管同关会让输出节点浮空保持旧值；多级级联时应留足 break-before-make 死区与建立时间。
