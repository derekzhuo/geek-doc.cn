# xv6 UART 控制台中断链路实测

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-uart-console-interrupt.html

在 QEMU `virt` 上启动 xv6-riscv（固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`），用一组只读计数器跟踪一次键盘输入从 PLIC 到等待进程被唤醒的完整路径：

- `plic.c`：`plic_claim()` / `plic_complete()` 受理与完成次数；
- `trap.c`：`devintr()` 认领 `UART0_IRQ=10` 的次数；
- `uart.c`：`uartintr()` 入口、发送路径 `tx_busy` 唤醒、从 RHR 取出的输入字符数；
- `console.c`：`consoleintr()` 入口、存入 `cons.buf` 的字符数、`wakeup(&cons.r)`、`consoleread()` 入睡/醒来/返回行的次数。

实验只增加计数与一个只读系统调用 `uartcnt(idx)`（`SYS_uartcnt 23`），不改任何原有分支条件。用户程序 `uartprobe` 先 fork 子进程在 `read(0)` 上阻塞，父进程 `pause(20)` 后打印 `XO026_WAIT` 与 `wait` 快照；串口驱动看到标记后逐个发送 `a`、`b`、`c`、`\n`，子进程读满一行经管道回传，父进程打印 `after` 快照。

## 环境

- Docker 镜像 `geek-eda:xv6`（ID `sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`）
- xv6-riscv `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- QEMU 8.2.2、`riscv64-unknown-elf-gcc` 13.2.0、`gdb-multiarch` 15.1、容器 Python 3.12.3
- QEMU：`-machine virt -bios none -kernel kernel/kernel -m 128M -smp 1 -display none -serial pipe:<prefix> -monitor none -global virtio-mmio.force-legacy=false -drive file=fs.img,if=none,format=raw,id=x0 -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0`

## 运行

```bash
./run.sh
python3 verify_results.py results
```

`run.sh` 在容器内把 `/opt/xv6` 复制到 `/tmp/xv6-xo026`，确认提交一致且工作区干净，应用 `xv6-uartcount.patch`、拷入 `user/uartprobe.c`，构建 `kernel/kernel` 与 `fs.img`，再用 `qemu_driver.py` 驱动会话；结束后恢复临时工作副本并保存空的 `upstream-before.diff` / `upstream-after.diff`。`verify_results.py` 离线核对 102 项，包括三次快照顺序、计数器单调性、每条分支的精确增量与日志锚点顺序。

## 关键结果

以下为 `results/uartcnt.log`（`results/run1.log` 中的 `XO026_CNT` 行原样摘录）：

| 计数器 | 含义 | `before` | `wait` | `after` |
|---|---|---:|---:|---:|
| `plic_claim` | `plic_claim()` 调用次数 | 738 | 1401 | 2070 |
| `plic_complete` | `plic_complete()` 调用次数 | 738 | 1401 | 2070 |
| `devintr_uart` | `devintr()` 认领 `UART0_IRQ` | 688 | 1351 | 2020 |
| `uartintr` | `uartintr()` 入口 | 688 | 1351 | 2020 |
| `uartintr_txwake` | `tx_busy` 非 0 时的发送完成唤醒 | 674 | 1337 | 1998 |
| `uartintr_rx` | 从 RHR 取出的输入字符 | 13 | 13 | 17 |
| `consoleintr` | `consoleintr()` 入口 | 13 | 13 | 17 |
| `console_stored` | 存入 `cons.buf` 的字符 | 13 | 13 | 17 |
| `console_wakeup` | 行到齐后的 `wakeup(&cons.r)` | 2 | 2 | 3 |
| `consoleread_sleep` | `consoleread()` 在 `cons.r == cons.w` 上入睡 | 2 | 3 | 3 |
| `consoleread_wake` | 从 `sleep()` 恢复后继续持锁 | 2 | 2 | 3 |
| `consoleread_ret` | `consoleread()` 返回一整行 | 13 | 13 | 14 |

要点：

- `before→wait`：子进程已阻塞在 `read(0)`，`consoleread_sleep` +1，而 `consoleread_wake` / `consoleread_ret` 不变；此时 UART 中断仍增加 663 次（`plic_claim` / `devintr_uart` / `uartintr` / `uartintr_txwake` 同增 663），`uartintr_rx` 保持 13，说明这些中断全由输出发送路径触发，并未收到按键输入。
- `wait→after`：输入 `abc\n` 四个字符后 `uartintr_rx`、`consoleintr`、`console_stored` 各 +4；只有换行符触发 `console_wakeup` +1，`consoleread_sleep` 不变，`consoleread_wake` 与 `consoleread_ret` 各 +1；`XO026_READ n=4 hex=6162630a`。
- `wait→after` 的 `uartintr` 共 +669，其中 665 次来自快照与结果打印的发送中断，只有 4 次对应输入字符；所以“UART 中断次数”不等于“按键次数”，要看 `uartintr_rx` 与 `consoleintr`。
