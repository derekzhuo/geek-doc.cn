# RC 充放电时间常数：ngspice-47 复现实验

本目录配套公众号文章《RC 充电为什么总卡在尾巴上？一个 τ 只到 63.2%》，对应站点原文
`https://geek-doc.cn/circuit/analog/rc-charge-discharge-tau.html`。

全部数据均由本机 `ngspice-47`（KLU 求解器）批处理实跑产生，未手工编造。参数为理想电阻、电容加非理想压控开关模型（Ron=0.01 Ω、Roff=1e9 Ω、Vt=2.5 V、Vh=0.01 V）。

## 电路与模型参数

- 电源幅值 V_s = 5 V，R1 = 1 kΩ，C1 = 1 µF（充电时间常数 τ_c = R1·C1 = 1 ms）。
- 放电支路电阻 R_d = 500 Ω，放电时间常数 τ_d = R_d·C1 = 0.5 ms（与充电时间常数不同）。
- 仿真开头加 `uic` 且电容写 `ic=0`，避免直流工作点把电容预充到 5 V 而看不到充电过程。

## 两个网表

1. `rc_square.cir`：5 V、12 ms 高电平、24 ms 周期的方波激励 `PULSE(0 5 0 1u 1u 12m 24m)`，经 R1 对 C1 充放电（方波下充放电都走 R1，τ 同为 1 ms）。
   - `.measure tran t_632 when v(cap)=3.160603 rise=1` 实测 63.2% 时刻。
2. `rc_switch.cir`：直流 5 V 经 `S_chg` + R1 充电，10 ms 时 `S_chg` 断开、10.002 ms 时 `S_dis` 闭合，切入 R_d = 500 Ω 放电支路。电容电流取 `@r1[i]-@rd[i]`（规定流入电容上极为正）。

## 如何运行

依赖：`ngspice`（47 或兼容版本）、`python3`（仅标准库）。

```bash
./run.sh
# 或分步：
ngspice -b rc_square.cir
ngspice -b rc_switch.cir
python3 run.py
```

`run.py` 会重新运行两个 `.cir` 写出 `.log` 与原始 `raw_*.dat`，线性插值到均匀网格生成干净的 `.dat`，计算 `summary.json` 后删除 `raw_*.dat`。

## 导出数据列说明

- `rc_square.dat`：`t_ms  V_in_V  V_C_V  I_C_mA`（0~24 ms，步长 0.005 ms）
- `rc_switch.dat`：`t_ms  V_C_V  I_C_mA  V_ctrl_chg  V_ctrl_dis`（0~16 ms，步长 0.002 ms）

## 关键实测结果（摘自 summary.json 与日志）

| 项目 | 理论值 | ngspice 实测 |
|---|---|---|
| 充电到 63.2% 的时间 t_632 | 1.0000 ms | 1.0005 ms（日志 `.measure` 为 1.00050e-03 s） |
| t = 1 ms 时 V_C | 3.1606 V（63.21%） | 3.1597 V，I_C = 1.8403 mA |
| t = 2 ms 时 V_C | 4.3233 V（86.47%） | 4.3230 V，I_C = 0.6770 mA |
| t = 3 ms 时 V_C | 4.7511 V（95.02%） | 4.7509 V，I_C = 0.2491 mA |
| t = 5 ms 时 V_C | 4.9663 V（99.33%） | 4.9663 V，I_C = 0.0337 mA |
| 起充初刻电流（方波 0.5 ms 前外推） | 5.00 mA | 曲线起始 +5 mA，0.5 ms 处 3.0342 mA |
| 切换前 9.99 ms 的 V_C / I_C | 5 V / 0 mA | 4.99977 V / 0.000229 mA |
| 放电开关导通时刻 t_sw | 约 10.002 ms | 10.0025 ms（V_ctrl_d 过 2.5 V） |
| 切换瞬间电容电压 | 不突变 | 切换时 4.9997 V |
| 放电初刻电流（t_sw+2 µs） | 约 −10 mA（−V_C/R_d） | −9.9594 mA（波形标注约 −9.97 mA 峰值区） |
| 放电后 1 个 τ_d（t_sw+0.5 ms） | 1.8394 V（36.8%） | 1.83934 V，降到初值 36.8% 的相对时间 0.50001 ms |
| 方波 12 ms 放电 1 ms 后（13 ms 处） | 1.8394 V | 13.000 ms 处 1.8421 V，36.8% 交叉在 13.00149 ms |

注：放电初刻理论 −5/0.5kΩ = −10 mA；因开关 1 µs 过渡与步长插值，t_sw+2 µs 采样读数为 −9.9594 mA，图 2 红点取初刻峰区标 −9.97 mA。
