# 二极管反向恢复损耗实验（CB039）

同一换流电路下对比三档 `TT`（0 / 20 ns / 50 ns）反向恢复参数与两档正向电流，记录 `Irr`、`trr`、`Qrr` 与反向电压应力。

## 运行

```bash
bash scripts/run.sh
```

输出写入 `results/run1.log`。脚本要求本机有 `ngspice`（本次实测为 ngspice-47）与 `python3`。

## 模型

- 驱动：`PULSE(-10 5 10u 5n 5n 9.995u 20u)`，正向 +5 V、反向 −10 V，边沿 5 ns。
- 回路：`Vs -> Ls(2 nH 寄生电感) -> R1(20 Ω 或 10 Ω) -> D1(阳极 d、阴极 0)`。
- 二极管：`Is=1e-7 N=1.1 Rs=0.05 CJO=10p`，`TT` 取 0 / 20 ns / 50 ns 三档。
- 测量窗口：第 40 µs 反向换流，`trr` 定义为从电流过零到反向电流回落到 `0.1·Irr` 以内的时间，`Qrr` 为该区间 |Id| 对时间积分，`Erec ≈ 反向电压 10 V × Qrr`（量级估算）。

## 说明

教学级 SPICE 模型，非具体型号数据手册；结果用于展示存储电荷与反向恢复的物理量级与趋势，不作器件选型承诺。对应文章见主站 `chip-design/beginner/diode-reverse-recovery-switching-loss.md`。
