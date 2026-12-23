# 采样电阻压降、功耗与 ADC 量程取舍实测（CB026）

对应的站点文档：`chip-design/beginner/current-sense-resistor-burden-voltage.md`。

## 实验目的

用 ngspice-47 对低边采样电阻跑 3 档阻值 × 2 档负载电流共 6 组合，核对压降（burden voltage）`V = I·R`、功耗 `P = I²R`、放大器输出 `G·I·R` 与 12 bit ADC 电流分辨率 `I_LSB = V_ADC_LSB/(G·R)` 的相互约束。

## 模型与假设（教学模型）

- 负载轨 `12 V`；恒流源强制 `1 A` 或 `5 A` 全部流过 `Rsense` 到地（低边采样，放大器输入共模等于 burden voltage）。
- 采样电阻 `10 / 50 / 100 mΩ`；放大器宏 `Eamp TABLE` 斜率 `G = 50`，输出钳位 `0~3.3 V`。
- ADC：12 bit、满量程 `3.3 V`，`1 LSB = 0.805664 mV`。

## 复现

```bash
bash scripts/run.sh
```

输出 `results/run1.log`，含 6 组合仿真结果与按 10 mA / 1 mA 电流分辨率反推的阻值窗口。
