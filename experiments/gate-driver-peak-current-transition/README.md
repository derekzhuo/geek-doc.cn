# 栅极驱动峰值电流与栅压过渡时间实验（CB041）

10 V 栅驱、`Qg = 25 nC` 的等效线性栅极电容 `Cg = Qg / Vdrive = 2.5 nF`，驱动级用 `Bdrv 0 g I = min((V(drv) - V(g)) / Rtot, Ilim)` 表示：电压源 `Vdrive` 串总电阻 `Rtot`，同时受驱动器峰值电流 `Ilim` 限制。扫 `Rtot ∈ {2, 5, 10} Ω` × `Ilim ∈ {无限流, 0.5 A}` 共 6 组，记录峰值电流 `Ipeak`、栅压升到 3 V（进入导通）的时间 `t3` 与升到 9 V（90%）的时间 `t9`。

## 运行

```bash
bash scripts/run.sh
```

输出写入 `results/run1.log`。脚本要求本机有 `ngspice`（本次实测为 ngspice-47）与 `python3`，网表生成与统计在 `scripts/analyze.py`。

## 模型

- 驱动电压 `Vdrive = 10 V`，栅极等效电容 `Cg = Qg / Vdrive = 25 nC / 10 V = 2.5 nF`，初始电压 0 V，`.tran 0.02n 150n uic`。
- 驱动电流：`I = min((V(drv) - V(g)) / Rtot, Ilim)`，即纯电阻限流与驱动器峰值限流取小；`Ilim = 100 A` 代表不限流。
- 统计口径：`Ipeak` 为栅极电流最大值，`t3`、`t9` 为 `V(g)` 首次达到 3 V、9 V 的时刻（线性插值）。

## 说明

教学级一阶模型，用线性电容 `Cg = Qg/Vdrive` 等效栅极电荷，不含 `Qgs`/`Qgd` 分段与米勒平台，也不含栅极电阻自热与驱动输出饱和压降；`Qg = 25 nC` 为通用假设，不对应具体器件。对应文章见主站 `chip-design/beginner/gate-driver-peak-current-transition.md`。
