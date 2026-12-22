# xv6 定时器中断实测（Sstc stimecmp 节拍驱动 yield）

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-clint-timer-interrupt.html

在 QEMU `virt` 上启动 xv6-riscv（固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`），用一组只读计数器观察定时器中断从 `stimecmp` 到 `yield()` 的完整路径，并改小/改大 tick 间隔做三档对照：

- `start.c` `timerinit()`：置 `menvcfg.STCE` 与 `mcounteren.TM`，首次 `w_stimecmp(r_time() + 1000000)`；本固定提交走 Sstc 扩展，没有 CLINT `mtimecmp` 代码。
- `trap.c` `clockintr()`：`clockintr_cnt++`，hart 0 上 `ticks++` 并 `wakeup(&ticks)`，再以 `w_stimecmp(r_time() + IV)` 排下一次。
- `trap.c` `devintr()`：`scause == 0x8000000000000005L` 时 `devintr_timer_cnt++` 后调 `clockintr()`，返回 2。
- `trap.c` `usertrap()` / `kerneltrap()`：`which_dev == 2` 时分别计 `ut_timer_cnt`、`kt_timer_cnt` 再 `yield()`。
- `proc.c` `yield()`：入口计 `yield_cnt`，把进程置 RUNNABLE 后 `sched()`。

插桩只加计数与一个只读系统调用 `tickcnt(idx)`（`SYS_tickcnt 24`），不改分支条件；三次运行仅用 `sed` 替换 `clockintr()` 中的 `r_time() + 1000000` 为 100000 / 1000000 / 5000000（各字节耗时不同，`results/intervals.log` 记下每档 `kernel_sha256`），跑完 `git checkout -- .` 还原临时副本。

用户程序 `timerprobe <pause_ticks>` 先打印 `before` 快照（6 行），fork 两个死循环子进程，父进程 `pause(N)` 后 `kill` 两子并 `wait`，再打印 `after` 快照与 `XO027_DONE`。三档的 `N` 分别为 200 / 20 / 4 个 tick，目标都是约 2 秒墙钟（QEMU 10 MHz 时基，1,000,000 tick ≈ 0.1 秒）。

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

`run.sh` 在容器内把 `/opt/xv6` 复制到 `/tmp/xv6-xo027`，确认提交一致且工作区干净，应用 `xv6-tickcount.patch`、拷入 `user/timerprobe.c`，一次 `make -j2 kernel/kernel fs.img` 后对三档间隔逐次 `sed kernel/trap.c` + 重编 `kernel/kernel` + 启动 QEMU；每档保存 `results/run-<IV>.log` 与 `results/tickcnt-<IV>.log`（12 行）。结束后恢复临时工作副本并保存空的 `upstream-before.diff` / `upstream-after.diff`。`verify_results.py` 离线核对 251 项。

## 关键结果

三次运行（`results/tickcnt-<IV>.log`，与 `run-<IV>.log` 中间 12 行逐字一致）：

| interval（tick） | pause_ticks | 快照 | `clockintr` | `devintr_timer` | `ut_timer` | `kt_timer` | `yield` | `ticks` |
|---:|---:|---|---:|---:|---:|---:|---:|---:|
| 100000（10ms） | 200 | before | 90 | 90 | 1 | 34 | 35 | 90 |
| 100000（10ms） | 200 | after | 299 | 299 | 204 | 38 | 242 | 299 |
| 1000000（100ms） | 20 | before | 9 | 9 | 0 | 2 | 2 | 9 |
| 1000000（100ms） | 20 | after | 32 | 32 | 20 | 3 | 23 | 32 |
| 5000000（500ms） | 4 | before | 2 | 2 | 0 | 0 | 0 | 2 |
| 5000000（500ms） | 4 | after | 8 | 8 | 4 | 0 | 4 | 8 |

增量与守恒：

| interval | Δclockintr | Δut_timer | Δkt_timer | Δyield | Δclockintr − Δyield | yield 连乘比 |
|---:|---:|---:|---:|---:|---:|---:|
| 100000 | 209 | 203 | 4 | 207 | 2 | 207 / 21 ≈ 9.86 |
| 1000000 | 23 | 20 | 1 | 21 | 2 | 21 / 4 = 5.25 |
| 5000000 | 6 | 4 | 0 | 4 | 2 | — |

要点：

- 每次快照都满足 `ticks == clockintr == devintr_timer`（单 hart）、`yield == ut_timer + kt_timer`；三档的 Δ 也满足 `Δyield == Δut_timer + Δkt_timer`。
- 三档都出现 `Δclockintr − Δyield == 2`：两个死循环子进程被 `kill` 后，各自在“下一次用户态陷入”的入口处先被 `killed(p)` 判走并 `kexit`，这一 tick 的 `clockintr_cnt` 和 `devintr_timer_cnt` 已加，但走不到 `which_dev == 2 → yield()`。除此之外每一个 tick 都精确对应一次 yield。
- `Δut_timer` 为 203 / 20 / 4，分别不低于 `pause_ticks` 的 200 / 20 / 4；10ms 档多出的 3 次是 `pause` 返回、`kill`/`wait`/打印窗口里的用户态 tick。占用 CPU 的两个子进程按 tick 颗粒轮转：10ms 档 2 秒内被抢占 200 余次，500ms 档只有 4 次。
- `Δclockintr` 与 `Δyield` 的跨档比值约 9.1 / 3.8 与 9.9 / 5.3，方向与 `100000:1000000:5000000` 的 10:1 与 5:1 一致；偏差来自固定开机与打印窗口的少量 tick（`before` 快照本身因 boot 时长不同而不同，已扣除）。

## 文件

- `xv6-tickcount.patch`：9 个文件 50 插入 2 删除（`trap.c`、`proc.c`、`defs.h`、`syscall.h/c`、`sysproc.c`、`user/user.h`、`user/usys.pl`、`Makefile`），不含 `user/timerprobe.c`。
- `timerprobe.c`：用户程序，`run.sh` 中拷入 `user/timerprobe.c`。
- `qemu_driver.py`：串口管道驱动，发 `ls` 与 `timerprobe <N>`，等 `XO027_DONE` 后退出。
- `verify_results.py`：解析三份 12 行计数 log、`intervals.log`、`environment.log`、`restore-check.txt`、`source-snapshot.txt` 与三份 `run-<IV>.log` 锚点顺序，输出 `ALL 251 CHECKS PASSED`。
- `results/`：`run-100000.log`、`run-1000000.log`、`run-5000000.log`（各 47 行）、`tickcnt-*.log`（各 12 行）、`intervals.log`、`environment.log`、`source-snapshot.txt`、`restore-check.txt`、`commit.txt`、空的 `upstream-before.diff` / `upstream-after.diff`。
