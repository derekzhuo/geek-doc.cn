# I²C 上拉阻值与总线电容：ngspice 实测窗口

配套文章：`chip-design/beginner/i2c-pullup-rise-time-bus-capacitance.md`（站点 `geek-doc.cn`）。

## 实验内容

在 `VDD=3.3 V`、`VOL(max)=0.4 V`、`IOL(max)=3 mA`（Standard-mode / Fast-mode）条件下，用 ngspice-47 对 3 档上拉电阻（1.0 kΩ / 2.2 kΩ / 4.7 kΩ）× 2 档总线电容（100 pF / 400 pF）做瞬态仿真，量出低电平稳态 `VOL` 与释放后的 0.3VDD→0.7VDD 上升时间 `tr`，并与 NXP UM10204 Rev. 7.0 §7.1 的 `tr = 0.8473 × Rp × Cb` 对照。

低电平下拉用一个线性等效模型 `Rsink=133.333 Ω`（在 3 mA 下压降 0.4 V）表示，不是某个具体厂商的晶体管模型；因此 `VOL` 与 `IOL` 的结论限于该线性下拉模型，不代替器件数据手册的 `VOL–IOL` 曲线。

## 文件

- `scripts/run.sh`：生成 6 组 ngspice 网表、跑瞬态、解析 `VOL`/`IOL`/`tr` 并打印 `Rp(min)` 与各模式 `Rp(max)`；
- `results/run1.log`：本次完整运行输出（UTC `2026-12-23T20:48:25Z`）。

## 复现

```bash
cd experiments/i2c-pullup-rise-time-bus-capacitance
bash scripts/run.sh
```

依赖 `ngspice`（本次为 ngspice-47）与 `python3`。
