# NMOS 传输管逻辑：传 0 强、传 1 弱的 ngspice 复现

配套文章：[单 NMOS 传输管为什么传不满 3.3 V：阈值损失、体效应与传输门补齐](https://geek-doc.cn/circuit/digital/nmos-pass-transistor-logic.html)

本实验用 ngspice 复现三个结论：单 NMOS（N 型金属氧化物半导体场效应晶体管）传输管传高电平会掉阈值、传低电平几乎不掉；掉多少不只由零偏阈值电压决定，体效应还会再抬高一截；把 NMOS 与 PMOS（P 型金属氧化物半导体场效应晶体管）并联成互补传输门（Transmission Gate，TG）后，高低两端都能贴住电源轨。

## 模型与条件

不依赖任何外部工艺模型文件，网表自带 LEVEL=1 教学模型，任何装了 ngspice 的机器都能直接跑：

| 参数 | NMOS | PMOS |
|---|---|---|
| 模型级别 | LEVEL=1 | LEVEL=1 |
| 零偏阈值 VTO | 0.7 V | −0.7 V |
| 跨导参数 KP | 120 µA/V² | 60 µA/V² |
| 体效应系数 GAMMA | 0.4 V^0.5 | 0.4 V^0.5 |
| 表面势 PHI | 0.7 V | 0.7 V |
| 沟道长度调制 LAMBDA | 0.02 V⁻¹ | 0.02 V⁻¹ |
| 宽长比 W/L | 10 µm / 1 µm | 20 µm / 1 µm（同 β） |

公共条件：VDD = 3.3 V，温度 27 ℃，`reltol=1e-6`、`abstol=1e-12`、`vntol=1e-7`；瞬态负载电容 1 pF，直流传输曲线负载电阻 10 MΩ。NMOS 衬底（体）接 0 V，PMOS 衬底接 VDD。

## 复现命令

```bash
cd experiments/nmos-pass-transistor-logic
make            # 跑全部 7 个网表，生成 results/*.log、*.csv 与汇总 results/run1.log
make summary    # 只打印 results/run1.log
make clean      # 删除 results 下的日志与 CSV
```

也可以单独跑：`ngspice -b nmos-pass.cir`。原始输出分别保存在 `results/<网表名>.log`，`results/run1.log` 是用 Makefile 从这些原始输出里抽取的实测行，逐行可核对。

## 网表说明

| 网表 | 电路与扫法 |
|---|---|
| `nmos-pass.cir` | 单 NMOS 瞬态：传 1（输入接漏、输出接源、栅接 3.3 V）与传 0（输出电容预充 3.3 V，输入在 1 ns 跌到 0） |
| `nmos-vtc-pass1.cir` | 单 NMOS 直流传输曲线：输入 0→3.3 V，输出 10 MΩ 下拉 |
| `nmos-vtc-pass0.cir` | 单 NMOS 直流传 0 曲线：输入 3.3→0 V，输出 10 MΩ 上拉到 VDD |
| `nmos-chain.cir` | 三级 NMOS 传输管串联，栅极全接 3.3 V，检查阈值损失是否逐级累加 |
| `cmos-tg.cir` | 互补传输门瞬态：NMOS 栅 3.3 V、PMOS 栅 0 V，传 1 与传 0 |
| `tg-vtc-pass1.cir` | 互补传输门直流传 1 曲线，输出 10 MΩ 下拉 |
| `tg-vtc-pass0.cir` | 互补传输门直流传 0 曲线，输出 10 MΩ 上拉 |
| `cmos-inverter-weak-high.cir` | 标准 CMOS 反相器分别由弱高 2.230801 V 与理想高 3.3 V 驱动时的静态直通电流 |

## 实测结果（ngspice-47，摘自 results/run1.log）

| 量 | 实测值 | 含义 |
|---|---|---|
| `voh_nmos_tran` | 2.24723 V | 单 NMOS 传 1，2 µs 时输出（Vin = 3.30000 V） |
| `vol_50ns` | 4.59177e−86 V ≈ 0 | 单 NMOS 传 0，50 ns 已拉到 0（初值 `vol_init` = 3.30000 V） |
| `voh_nmos_dc` | 2.230801 V | 单 NMOS 直流传 1 平台 |
| `loss_nmos_dc` | 1.069199 V | 3.3 − 2.230801；其中 VTO 贡献 0.7 V，体效应抬阈值约 0.369 V |
| `vol_nmos_dc` | 2.633657e−14 V ≈ 0 | 单 NMOS 传 0 直流低电平 |
| `chain_n3_50ns` / `chain_n3_1990ns` | 2.10531 V / 2.24406 V | 三级串联：50 ns 明显更慢，末值仍停在约 2.24 V |
| `voh_tg_tran` / `voh_tg_dc` | 3.30000 V / 3.299894 V | TG 传 1 贴住 VDD，`loss_tg_dc` 仅 1.057683e−4 V |
| `vol_tg_tran` / `vol_tg_dc` | 1.01355e−9 V / 1.262805e−112 V ≈ 0 | TG 传 0 同样贴住地 |
| `i_weak_high` / `i_ideal_high` | 8.710381e−5 A（87.10 µA）/ 3.31e−12 A | 弱高驱动标准 CMOS 反相器时，NMOS 与 PMOS 同时导通形成直流直通；满幅时几乎为零 |

## 关于数值的边界

- 这是 LEVEL=1 教学模型的 SPICE 仿真，不是硅片实测；真实工艺的阈值、体效应系数、短沟道效应和温度角会改变具体电压，但「传 1 少一个阈值以上、传 0 强」的不对称不会变。
- 瞬态 2 µs 的 2.24723 V 与直流 10 MΩ 负载下的 2.230801 V 差约 16 mV：前者末刻几乎无直流负载，后者有 0.223 µA 的负载电流，属正常差异。
- 三级串联的末级并没有掉 3 倍阈值：栅极都被钳在 VDD 时，每级的上限由 `VGS = VDD − Vout = Vth(Vout)` 决定，损失不累加，代价是导通电阻变小带来的传播延迟。
- 阈值损失还可以通过栅极升压（bootstrapping）、电平恢复器或接收端施密特/CMOS 反相器补齐；互补传输门只是最直接、全摆幅的做法，但要多一颗 PMOS 与互补使能信号。
