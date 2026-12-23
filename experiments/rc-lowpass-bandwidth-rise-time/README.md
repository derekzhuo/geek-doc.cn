# RC 低通截止频率、10%–90% 上升时间与负载效应实测（CB014）

对应的站点文档：`chip-design/beginner/rc-lowpass-bandwidth-rise-time.md`。

## 实验目的

用 ngspice-47 同时做交流扫频与阶跃瞬态，核对 RC 低通的 `fc = 1/(2πτ)`、`tr(10%–90%) = ln(9)·τ ≈ 2.1972τ ≈ 0.35/fc`，以及并联负载 `Rload` 对直流增益与时间常数 `τ_eff = (R || Rload)·C` 的双重影响。

## 模型与假设（教学模型）

- 输入阶跃 `0 → 1 V`（上升沿 1 ns），交流激励 `AC 1`，扫频 1 Hz–10 MHz（20 points/decade）。
- `fc` 取相对直流增益下降 3 dB 的频率，在相邻频点间按对数频率线性插值。
- `tr` 取输出最终值的 10% → 90% 时间差。
- 5 组合：`1k/1n`、`10k/1n`、`1k/10n`（无负载），`10k/10n + 10k` 负载，`10k/1n + 1k` 负载。

## 复现

```bash
bash scripts/run.sh
```

输出写入 `results/run1.log`，含理论 `τ`、`fc`、`tr`、直流增益与仿真值逐项对照。
