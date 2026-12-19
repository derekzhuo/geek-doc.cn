# 桥式整流电容滤波纹波实验

**对应教程**：https://geek-doc.cn/chip-design/beginner/diode-bridge-capacitor-ripple.html

用 ngspice 比较单相桥式整流电容滤波电路的 2×2 参数矩阵：电容取 470 µF、2200 µF，负载电阻取 120 Ω、60 Ω。所有纹波、导通角、峰值电流和反向电压都由同一份瞬态仿真原始数据提取。

> 二极管使用网表中公开参数的 `DGENERIC` 通用教学模型，不对应 1N400x、1N540x 或任何具体型号，也不是实物测试结果。模型没有反向恢复、自热、封装寄生参数；输入为理想正弦源，电容无 ESR，变压器漏感和线路阻抗未建模。

## 固定条件

- 输入：12 Vrms，50 Hz，峰值 16.9706 V。
- 二极管：`Is=1e-9 A`、`N=1.7`、`Rs=0.05 Ω`、`Cjo=50 pF`、`Vj=0.7 V`、`M=0.333`、`tt=0`。
- 温度：27 °C；负载为线性电阻；仿真结束于 1.2 s。
- 稳态统计窗口：1.12–1.20 s，正好四个输入周期。
- 输出纹波：窗口内 `v(out)` 最大值减最小值，即峰峰值。
- 输出平均电流：窗口内平均输出电压除以负载电阻。
- 导通区间：D1 电流连续高于 1 mA 的区间，线性插值过阈值时刻；每管每个 20 ms 输入周期导通一次。
- 导通角：`360° × 50 Hz × t_on`。表中的起止角也以输入正弦正半周过零点为 0°。
- 反向电压：每管阳极到阴极电压最小值的相反数，表中取四管最大值。

## 复现

需要 ngspice 47，且 `ngspice` 在 `PATH` 中。运行和提取只使用 Python 标准库：

```bash
cd experiments/diode-bridge-capacitor-ripple
python3 run_experiments.py | tee results/run1.log
```

绘图需要 matplotlib。本文图形使用 matplotlib 3.11.2 生成：

```bash
python3 plot_results.py --output results/waveforms.svg
```

脚本读取 `results/<case>.raw`，默认输出 `results/waveforms.svg`。如果只需重新计算指标而不重新仿真，可在 Python 中导入 `read_raw()` 与 `measure()`；当前入口会依次重跑四个案例。

## 结果

| C (µF) | Rload (Ω) | Vout 平均 (V) | Iout 平均 (A) | 纹波峰峰 (V) | D1 导通 (ms) | 导通角 (°) | Id 峰值 (A) | 最大反向电压 (V) |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 470 | 120 | 14.310 | 0.1193 | 2.011 | 2.589 | 46.61 | 1.087 | 16.113 |
| 470 | 60 | 13.548 | 0.2258 | 3.529 | 3.250 | 58.50 | 1.549 | 16.090 |
| 2200 | 120 | 14.897 | 0.1241 | 0.4778 | 2.026 | 36.47 | 1.482 | 16.024 |
| 2200 | 60 | 14.642 | 0.2440 | 0.9154 | 2.299 | 41.37 | 2.446 | 16.004 |

完整字段、近似公式对照和周期间漂移见 `results/metrics.csv` 与 `results/metrics.json`。`results/run1.log` 是矩阵运行摘要，各案例另有 `.cir` 与 `.log`。`.raw` 是可由网表重新生成的波形文件，不纳入版本控制。

## 文件

- `bridge_template.cir`：固定输入、教学二极管模型和瞬态分析设置。
- `run_experiments.py`：生成四个案例、调用 ngspice、解析 ASCII rawfile、提取指标。
- `plot_results.py`：绘制一个输入周期的输出电压和 D1 电流。
- `results/metrics.csv`、`results/metrics.json`：可追溯的汇总数据。
- `results/run1.log`：运行摘要；`results/<case>.log`：ngspice 原始日志。
