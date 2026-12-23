# 高边 N-MOS 自举电容实验（CB042）

12 V 半桥的高边 NMOS 用自举电容加自举二极管供电：低边导通时 `sw` 被拉低，12 V 经 `Dboot` 给 `Cboot` 充电；高边导通时 `sw` 抬高，`Cboot` 上的电压随高边栅驱负载放电。本实验对比 `Cboot` 三档（10 nF / 100 nF / 1 µF）与高边占空比两档（0.5 / 0.9），记录自举电压最低值、压降、高边最小 `Vgs` 与上电建立时间。

## 运行

```bash
bash scripts/run.sh
```

输出写入 `results/run1.log`。脚本要求本机有 `ngspice`（本次实测为 ngspice-47）与 `python3`。

## 模型

- 电源：`Vcc = Vbus = 12 V`，开关频率 50 kHz（周期 20 µs），死区 200 ns。
- 自举支路：`Dboot` 从 `Vcc` 到 `vb`（`Is=1e-7 N=1.1 Rs=0.05`），`Cboot` 接在 `vb` 与 `sw` 之间。
- 栅驱负载：`Bload vb sw I = 5.2m*V(ctrl)`，只在 `ctrl`（高边导通命令）期间从自举电容抽取 5.2 mA（约等效开关栅驱平均电流）。
- 高边开关：`Mhs` 漏极 `Vbus`、源极 `sw`、栅极 `gh`；浮动栅驱 `Bgh` 输出幅值受 `V(vb,sw)` 限制，低于 6 V 时线性关断（模拟欠压锁定）。
- 低边开关：`Mls` 源极接地，栅极 10 V 脉冲，先导通给 `Cboot` 充电。
- 判据：稳定窗口 60~100 µs 统计自举电压 `Vc = V(vb) - V(sw)`、高边导通窗口最小 `Vgs` 与从 0 充到 11 V 的建立时间。

## 说明

教学级模型，不针对具体驱动器芯片；`5.2 mA` 是等效栅驱平均电流假设，用于展示自举电容选取 `ΔV ≈ I_load·T_on/Cboot`、占空比上限与启动充电前提。对应文章见主站 `chip-design/beginner/high-side-nmos-bootstrap-basic.md`。
