# XO-044 xv6 管道实现与背压实测

固定上游提交：`fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
固定镜像：`geek-eda:xv6`（QEMU 8.2.2 / `qemu-system-riscv64` / `riscv64-unknown-elf-gcc` 13.2.0）

本实验不修改上游语义，只在 `/opt/xv6` 的临时副本上挂 13 项只读计数器（`kernel/pipe.c`），新增 23 号系统调用 `SYS_pipestat` 读回计数器，并编译用户程序 `pipeprobe.c`。四组场景覆盖：小数据量无阻塞传输、满 512 字节环后的写者阻塞与读者唤醒、读端先行关闭时写者返回 -1 且零字节复制、写端先行关闭时读者立即读到 EOF（0）且不睡眠。

复现：

```bash
./run.sh
python3 verify_results.py results
```

`run.sh` 会记录环境、源码快照、QEMU 串口原始日志 `results/run1.log`、提取的 `results/pipeprobe.log` 与恢复校验 `results/restore-check.txt`；临时副本与 `/opt/xv6` 均恢复为干净上游提交。
