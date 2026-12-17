# ready/valid 跨时钟域最小实验

**对应教程**：https://geek-doc.cn/soc-qemu/foundation/ready-valid-cdc-fundamentals.html （文章上线后生效）

这个实验用两个周期分别为 10 ns 和 13 ns 的时钟，对照两种跨域方式：

1. 源端发出只持续一个 A 时钟周期的 valid 脉冲，不等待反馈。四个定向脉冲中，`a4` 落在两个 B 域采样沿之间，因此被漏掉；两级触发器也不能恢复这个已经丢失的脉冲。
2. 源端保持 valid 和 8 位数据，直到 B 域确认经过两级同步返回；B 域收到请求后锁存数据并返回 ack，源端等 ack 撤销后才开始下一项。四项测试向量逐项核对，检查丢失、重复、错序以及等待期间的数据变化。

## 运行

需要 Icarus Verilog 13 或兼容版本，支持 `-g2012`。

```bash
make clean run
```

只编译并运行，不保存日志时直接执行 `make run`。波形写入 `build/waves.vcd`，可用 GTKWave 打开。

保存完整运行记录：

```bash
make clean run 2>&1 | tee results/run1.log
```

## 文件

- `rtl/cdc_ready_valid.v`：两级同步器、保持请求的源端和返回 ack 的接收端。
- `tb/tb_cdc_ready_valid.sv`：确定性时钟相位、窄脉冲反例、四项安全传输记分板。
- `results/run1.log`：实际运行输出。

## 本次结果

在 Icarus Verilog 13.0 下，四项窄脉冲中直接采样和同步后事件均为 3 次，`a4` 丢失；安全对照完成 `source_done=4`、`rx=4`，`data_errors=0`、`duplicates=0`、`hold_checks=20`，最终输出 `TEST_RESULT: PASS`。`data_errors` 汇总数据/顺序、额外接收、未知值和 VALID/DATA 保持违例，`hold_checks` 是前一拍仍在等待时执行的保持检查次数。完整时刻与计数见 `results/run1.log`。

## 边界

Icarus Verilog 不模拟触发器亚稳态。这里的丢失来自确定性的脉冲宽度和采样沿位置，不是亚稳态仿真；两级触发器只用于降低单比特控制信号的亚稳传播风险。

安全对照是用于说明“保持请求并等待确认”的最小四相位教学机制，不是完整异步 FIFO、高吞吐握手适配器或可直接流片的 CDC IP。它不包含完整时序约束、复位域处理、随机压力回归、MTBF 计算或 CDC 工具签核。
