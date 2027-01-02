# GS-008 · geek-soc64 PLIC claim/complete 与 UART RX 外部中断

配套站点文章：`/soc-qemu/geek-soc-plic-claim-complete.md`（geek-doc.cn，M3 v0.4 中断底座第二张卡）。

本目录保存红测→绿测→交叉印证的裸机固件、QEMU 机器补丁、复跑脚本与原始日志。

## 目录结构

- `gs008-plic-claim-complete.patch`：在 `geek_soc.c` 中引入 `hw/intc/sifive_plic.h`，创建 SiFive PLIC（4 个中断源、7 级优先级、hart 0 单个 M 模式 context、aperture 0x2000），临时映射到 `0x400000` 后摘除并以 priority 1 重定位进 64 KiB `mmio_window` 的 `0xa000` 槽；把 16550 UART 的 IRQ 输出接到 PLIC 输入线 3。`sifive_plic_create()` 内部已把 M 模式 external 输出接到 CPU `IRQ_M_EXT`。
- `firmware/`：裸机固件（`start.S` / `main.c` / `plic.c` / `plic.h` / `uart.c` / `uart.h` / `link.ld`），红绿两轮共用同一份 `firmware.bin`；`firmware-cross.bin` 仅把 `EXPECTED_RX` 从 1 改为 3 以做多字符印证。
- `Makefile`：交叉编译两份固件镜像与反汇编。
- `run_plic.py`：用 TCP socket chardev 向 16550 注入字符，`--mode red|green|cross`。
- `results/`：`red.log`、`green.log`、`run1.log`（cross）、`build-firmware.log`。

## 地址与 IRQ 映射

| 对象 | 绝对地址 | 窗口相对偏移 | 说明 |
|---|---|---|---|
| PLIC 基址 | `0x10a000` | `0xa000` | aperture `0x2000`，位于 MTIMER 与 MSWI 之间的空槽 |
| `source_priority[3]` | `0x10a00c` | `0xa00c` | 固件写 3（7 级优先级） |
| `pending` | `0x10a010` | `0xa010` | 读位 3 为 `0x8` |
| M 模式 `enable` | `0x10a020` | `0xa020` | 写 `0x8` 使能 IRQ 3 |
| M 模式 `threshold` | `0x10b000` | `0xb000` | 写 0 |
| M 模式 `claim` / `complete` | `0x10b004` | `0xb004` | 读返回 `3`，写 `3` 完成 |
| 16550 UART | `0x101000` | `0x1000` | IER RX 中断位 `0x01`，IIR `0xc4` 表示 RDI |
| 16550 UART IRQ | PLIC input 3 | — | QEMU `qdev_get_gpio_in(plic, 3)`，非硬件 IRQ+1 偏移 |

MMIO 窗口完整布局：`0x0000` finisher、`0x1000` UART、`0x2000..0x9fff` ACLINT MTIMER、`0xa000..0xbfff` PLIC、`0xc000..0xffff` ACLINT MSWI。

## 复跑

前置：QEMU 11.1.2 源码树先应用 GS-002～GS-007 补丁并构建，再应用本目录 `gs008-plic-claim-complete.patch` 重建 `qemu-system-riscv64`。红测则指向只含 GS-007 补丁的二进制。

```sh
make
python3 run_plic.py --qemu <green-qemu-system-riscv64> --firmware build/firmware.bin --mode red   # 用 GS-007 二进制
python3 run_plic.py --qemu <green-qemu-system-riscv64> --firmware build/firmware.bin --mode green
python3 run_plic.py --qemu <green-qemu-system-riscv64> --mode cross
```

红测判据：`GS008_PLIC_FAIL no_external_trap claim=0 mcause=0x0 prio=0 enable=0x0`、`GS008_PLIC_RED_OK`、`unimplemented-device lines: 7`、退出码 66。

绿测判据：`TRAP ext #1 mcause=0x800000000000000b ... claim=3 pending=0x0 iir=0xc4 lsr=0x61`、`RX #1 ch=71 ascii=G`、`GS008_PLIC_PASS ext_traps=1 claim=3 repeat=0`、`unimplemented-device lines: 0`、退出码 66。

交叉印证（`--mode cross`，突发 `GS8` 三字符）：三次外部陷入均 `claim=3`，`first_ch=71 last_ch=56`，前两次 `post_pending=0x8`（FIFO 尚有字符），第三次 `post_pending=0x0`，`repeat=0`，退出码 66。

## 已知边界

- 固件中断服务程序必须先读 RBR 并写 complete，再做串口打印：QEMU 16550 每次 THR 写都会调用 `serial_update_irq()`，若 RX FIFO 未排空就打印，会让 PLIC 再次锁存 pending，导致 complete 后的假陷入。
- QEMU 的 `sifive_plic_irq_request()` 只在 `level > 0` 时置 pending，不处理下降沿；pend 清零由 claim 读完成，claim 状态由 complete 写释放。
- GS-007 ACLINT MTIMER 的 `mtimecmp` 默认 0，所以陷入时 `mip=0x880`（MEIP `0x800` + 未使能的 MTIP `0x80`）；本实验未使能 `mie.MTIE`，不产生定时器陷入。
- 只验证 M 模式单 hart、4 源、7 级优先级的功能模型；未覆盖 S 模式委托、多 hart、嵌套中断抢占、真实中断延迟与电气时序。
