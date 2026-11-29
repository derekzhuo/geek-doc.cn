# 无毛刺门控时钟的 enable 相位与脉冲宽度实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-glitch-free-clock-gate-enable-test.html （教程上线后生效）

这个目录把同一组 enable 定向向量同时送到裸 AND 门控和低电平透明锁存门控。testbench 记录两个输出的每个高/低区间，核对边沿时刻、闭合脉冲宽度、最小高/低脉冲，并单独统计非源时钟边沿和非 10 ns 高脉冲。故障反例故意把 AND 的结构违规数预期设为零，用来证明功能比对通过不等于结构安全检查通过。

## 运行

需要 Icarus Verilog 13.0 与支持 SystemVerilog 的 `iverilog -g2012`。

```bash
make run
```

该命令依次运行五个正常场景，再运行 `high_fall` 错误参考。五个正常仿真均应返回 0；错误参考的原始 `vvp` 应返回非 0。脚本确认故障日志含 `TEST_FAIL` 和 `STRUCT_SUMMARY output=and expected=0 actual=2` 后，整个 `make run` 才返回 0。

也可以分别执行：

```bash
make normal
make fault
```

## 相位矩阵与测量口径

时钟从 0 ns 的低电平开始，周期 20 ns，高电平 10 ns。`timescale 1ns/1ps` 给出 1 ps 的时间精度，本组定向激励和判据使用整数纳秒；所有 enable 变化都避开时钟边沿。

| 场景 | enable 变化 | AND 高脉冲 | 锁存门控高脉冲 | AND 结构发现 |
|---|---|---|---|---:|
| `high_fall` | 2 ns 拉高，15 ns 高相位内拉低 | `[10,15)`，5 ns | `[10,20)`，10 ns | 2 |
| `high_rise` | 15 ns 高相位内拉高 | `[15,20)` 5 ns；`[30,40)` 10 ns | `[30,40)`，10 ns | 2 |
| `high_pulse` | 12 ns 拉高，16 ns 拉低 | `[12,16)`，4 ns | 无高脉冲 | 3 |
| `low_window` | 22 ns 拉高、26 ns 拉低、28 ns 再拉高 | `[30,40)`，10 ns | `[30,40)`，10 ns | 0 |
| `stable_low` | 2 ns 拉高并跨过上升沿，24 ns 低相位拉低 | `[10,20)`，10 ns | `[10,20)`，10 ns | 0 |

AND 的结构发现由两类规则组成：高脉冲宽度不是 10 ns，以及输出边沿不在源时钟对应边沿。`high_fall` 的两项分别是 15 ns 的非源下降沿和 5 ns 高脉冲。锁存门控另检查高相位内 `en_latched` 不得变化、输出上升时源时钟与锁存使能必须为 1、输出下降必须落在源时钟下降沿。

初始低区间从 0 ns 起算，第一次上升沿将其闭合；最后一个下降沿之后的低区间只标为 `window_open_excluded`，打印到观察窗末端但不参与最小低脉冲统计。没有完整高/低脉冲时，最小值记为 -1。所有区间采用左闭右开口径，因此宽度等于结束时刻减起始时刻。

## 本次测量结果

在 x86_64 macOS 26.5.2、Icarus Verilog 13.0 下执行 `make run`，五个正常场景均输出 `TEST_PASS`，最小闭合低脉冲如下。

| 场景 | AND 最小高脉冲 | AND 最小闭合低脉冲 | 锁存门控最小高脉冲 | 锁存门控最小闭合低脉冲 |
|---|---:|---:|---:|---:|
| `high_fall` | 5 ns | 10 ns | 10 ns | 10 ns |
| `high_rise` | 5 ns | 10 ns | 10 ns | 30 ns |
| `high_pulse` | 4 ns | 12 ns | 无 | 无 |
| `low_window` | 10 ns | 30 ns | 10 ns | 30 ns |
| `stable_low` | 10 ns | 10 ns | 10 ns | 10 ns |

错误参考仍让 `high_fall` 的功能边沿与宽度核对通过，但把 AND 结构发现预期错误地设成 0；实际得到 2 项发现，原始 `vvp` 退出 1。外层脚本识别这个预期失败后返回 0，最终输出 `REGRESSION_PASS normal_cases=5 wrong_references_caught=1 fault_raw_exit=1`。

## 文件

- `clock_gates.sv`：裸 AND 与低电平透明锁存门控的零延迟行为模型。
- `tb_clock_gate_enable.sv`：五组激励、事件记录、功能期望与结构检查。
- `run.sh`：正常回归、错误参考及退出状态核验。
- `results/run1.log`：完整回归记录，含实际命令和 PASS/FAIL 汇总。
- `results/normal_*.log`：五个正常场景的独立记录。
- `results/fault.log`：错误参考的原始失败记录。
- `results/*.vcd`：对应场景的波形。

编译生成的 `build/` 可用 `make clean` 删除。本实验只能证明零延迟离散事件模型中的边沿、区间和结构性质，不能证明工艺库 ICG 的物理最小脉宽、传播延迟、建立保持、亚稳态或时序签核；恰与源时钟同刻的 enable 竞争也不在这组向量的外推范围内。
