# D触发器采样竞争：驱动时刻隔离实验

**对应教程**：https://geek-doc.cn/chip-design/verification/dv-dff-sampling-race-isolation.html（教程上线后生效）

这份实验用 Icarus Verilog 对同一个上升沿 D 触发器施加四类激励：时钟沿前稳定驱动、同一仿真时刻的非阻塞驱动、沿后驱动，以及在相反时钟沿更新的无竞争驱动。testbench 检查 Q 值、上升沿计数、Q 事件计数和最近 Q 事件时刻，不把波形末值当作唯一判据。

## 运行

```bash
make run
```

正常模型应执行 7 项检查并全部通过，原始 `vvp` 退出码为 0。变异体把采样沿错误地改成下降沿，应使 7 项检查全部失败，原始 `vvp` 退出码为 1。外层 `make fault` 只有在原始反例非零且出现预定 `TEST_FAIL` 时才返回 0；`make run` 只有正常通过且反例如期被捕获时才返回 0。

分别运行：

```bash
make normal
make fault
```

## 文件

- `dff_sampling.sv`：正常上升沿模型与 `BUG_SAMPLE_NEGEDGE` 变异开关。
- `tb_dff_sampling.sv`：绝对时刻激励、调度观察与独立自检。
- `results/run1.log`：完整组合运行记录，含工具版本、原始退出码和汇总状态。
- `results/normal.log`、`results/fault.log`：两次仿真的独立原始输出。
- `results/normal.vcd`、`results/fault.vcd`：对应波形，可用 GTKWave 查看。

时间单位为 ns。这里的沿前、同沿和沿后只描述零延迟 RTL 的事件调度，不是标准单元的建立时间、保持时间或亚稳态测量。
