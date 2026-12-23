# ADC 分压输入源阻抗与采样电容加载实测（CB012）

对应的站点文档：`chip-design/beginner/adc-input-divider-source-impedance.md`。

## 实验目的

用 ngspice-47 定量核对电阻分压驱动 ADC 引脚时的两类误差：ADC 输入漏电流在戴维南等效电阻 `Rth = Rtop || Rbot` 上造成的直流偏移，以及采样开关闭合后 `Cs` 经 `Rth + Ron` 充电造成的建立误差。

## 模型与假设（教学模型，非具体器件数据手册）

- `VDD = 3.3 V`，两档对称分压 `10k/10k`（`Rth = 5 kΩ`）与 `100k/100k`（`Rth = 50 kΩ`），理想分压点 `Videal = 1.65 V`。
- 采样开关：`SW(Ron=100 Ω, Roff=1e12 Ω, Vt=0.5 V, Vh=0.1 V)`；采样电容 `Cs = 10 pF`，初始 `0 V`（最坏情形，上一次采到 0 V）。
- 采样窗口 `ts = 1 µs` 与 `4 µs`，在 `t = 10 µs` 闭合；`t = 40 µs` 读保持值核对保持阶段跌落。
- 输入漏电流 `Ileak = 0 / 1 µA`，方向从 ADC 引脚流向地（把分压点往下拉的最坏情形）。
- 量化口径：12 bit ADC，`1 LSB = 3.3/4096 = 0.805664 mV`，`1/2 LSB = 0.402832 mV`。

## 复现

```bash
bash scripts/run.sh
```

输出写到 `results/run1.log`，包含 2×2×2 = 8 组合的 `Vdiv_pre`、`Vcs_ts`、`dc_err_mV`、`acq_err_mV`、`total_err_mV`、`hold_droop_mV` 及 12 bit 1/2 LSB 所需最短采样时间。

## 解析式对照

- 直流偏移：`ΔVdc = Iin × Rth`（1 µA × 5 kΩ = 5 mV，1 µA × 50 kΩ = 50 mV）。
- 建立时间常数：`τ = (Rth + Ron) × Cs`（51 ns / 501 ns）。
- 建立误差：`ΔVacq = Vstep × exp(−ts/τ)`；满足 `1/2 LSB` 的最短采样时间 `ts_min = τ × ln(Vstep / (0.5 LSB))`。
