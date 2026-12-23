# 串联二极管 vs P-MOS 防反接实测（CB021）

对应的站点文档：`chip-design/beginner/reverse-polarity-protection-diode-mosfet.md`。

## 实验目的

用 ngspice-47 对比两种防反接方案在正常上电（+12 V）与电源反接（−12 V）下的压降、损耗和体二极管通路，并复现 P-MOS 栅极误接输入时退化为体二极管导电的坑。

## 模型与假设（教学模型，非具体器件曲线）

- 肖特基二极管：`D(Is=1e-7 N=1.1 Rs=0.15)`，阳极接电源输入、阴极接负载。
- P-MOS：`PMOS(VTO=-2.5 KP=0.02 RD=0.05 RS=0.05)`，**漏极接输入、源极接负载、栅极经 100 kΩ 拉到地**；SPICE 内建体二极管方向为漏极→源极，正常极性下反偏、反接时亦反偏而阻断。
- 负载：`12 Ω`（约 1 A）或 `6 Ω`（约 2 A）纯电阻；不做实物大电流试验。

## 复现

```bash
bash scripts/run.sh
```

输出 `results/run1.log`，含 7 个场景的 `Vin`、`Vout`、`Vdrop`、`Iload`、`Vgs`、`Ploss_mW` 与效率。
