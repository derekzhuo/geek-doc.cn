# 建立时间定向测试：沿前扫参实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-setup-window-directed-vectors.html

本目录用一个带可配置采样窗口的教学触发器，扫描 D 在时钟上升沿前 4000、3000、2000、1500、1000 ps 变化时的输出。窗口设为 2000 ps：稳定时间大于或等于窗口时采到新值，窗口内变化时输出 X。这个 2000 ps 只是教学参数，不是任何真实器件的建立时间指标，也不能用于时序签核。

## 复现

需要 Icarus Verilog 13.0 和 GNU Make：

```bash
make run
```

该命令依次运行：

1. 正常模型：5 项检查全过，`vvp` 退出 0。
2. 故障模型：定义 `BUG_IGNORE_SETUP_WINDOW`，忽略采样窗口；第 4、5 项失败，`vvp` 退出 1。
3. 修正复跑：重新运行正常模型，同一组第 4、5 项恢复通过，`vvp` 退出 0。

`run.sh` 同时比较正常与故障日志确实不同，检查故障恰好产生两项错误，并确认三份 VCD 均非空。最终 `REGRESSION_PASS` 才表示这三项条件共同满足。

## 文件

- `teaching_setup_ff.sv`：记录 D 最近变化时刻的教学触发器。
- `tb_setup_sweep.sv`：绝对时刻向量、独立期望、自检和 VCD 导出。
- `run.sh` / `Makefile`：正常、故障和修正复跑的一键入口。
- `results/normal.log`、`results/fault.log`、`results/recovery.log`：原始仿真输出。
- `results/run.log`：完整组合运行记录。

编译产物与 VCD 由 `.gitignore` 排除；运行后 VCD 位于 `results/`。所有仿真时刻以 ps 为单位。
