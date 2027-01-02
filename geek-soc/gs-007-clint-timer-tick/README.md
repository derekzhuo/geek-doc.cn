# GS-007 · geek-soc64 CLINT 定时器 tick

配套站点文章：`/soc-qemu/geek-soc-clint-timer-tick.md`（geek-doc.cn，M3 v0.4 中断底座首卡）。

本目录保存红测→绿测的完整固件、QEMU 机器补丁、复跑脚本与原始日志：

- `gs007-clint-timer-tick.patch`：在 geek-soc64 上创建 ACLINT MTIMER（0x2000，32 KiB，mtimecmp +0x0 / mtime +0x7ff8）与 MSWI（0xc000，16 KiB，msip +0x0），从 `system_memory` 摘除后以 priority 1 重定位进 `mmio_window`。
- `firmware/`：裸机定时器/软件中断固件，10 MHz `QEMU_CLOCK_VIRTUAL` 虚拟时基，`TIMER_TICK_DELTA=300000`（30 ms 虚拟），finisher 退出码 66。
- `run_clint.py`：`--mode red|green` 复跑红绿两轮，`--extra "-icount shift=0"` 复跑第二组绿测。
- `results/`：红测、两组绿测、固件构建与 gdbstub 尝试日志。

## 复跑

```sh
make
python3 run_clint.py --qemu <qemu-system-riscv64> --firmware build/firmware.bin --mode red
python3 run_clint.py --qemu <qemu-system-riscv64> --firmware build/firmware.bin --mode green
python3 run_clint.py --qemu <qemu-system-riscv64> --firmware build/firmware.bin --mode green --extra "-icount shift=0"
```

预期：红测 `GS007_TICK_FAIL mtime_not_advancing` + `GS007_TICK_RED_OK`；绿测 `GS007_TICK_PASS timer_traps=2 soft_traps=1` + `GS007_TICK_GREEN_OK`，exit_code=66。

## 边界

QEMU `QEMU_CLOCK_VIRTUAL` + 10 MHz timebase 属虚拟时钟 tick，不是周期精确硬件定时器；未验证 S 模式中断委托、跨 hart 广播、门级中断延迟与真实晶振误差。
