# xv6 usertrap 与 kerneltrap 分支计数实测

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-usertrap-kerneltrap.html

在 QEMU `virt` 上启动 xv6-riscv（固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`），用一份临时只读计数器给 `kernel/trap.c` 的 `usertrap()`、`kerneltrap()` 与 `devintr()` 分支插桩，统计一次 shell 交互会话里四类陷入来源各命中多少次：

- 系统调用：`usertrap()` 的 `r_scause() == 8` 分支（`ecall` 进入 `syscall()`）；
- 设备中断：`devintr()` 返回 1（PLIC 上报的 UART / virtio 中断）；
- 定时器中断：`devintr()` 返回 2（`clockintr()` 与 `yield()` 路径）；
- 异常：`sbrklazy()` 申请懒堆页后的首次写入触发 `scause=15`，走 `usertrap()` 的 `vmfault()` 分支。

实验只增加计数和一个只读系统调用 `trapcnt`，不改任何原有分支条件；串口驱动在用户程序自旋期间连续发送 12 个换行字符，制造 U-mode 下的设备中断与定时器中断。结束后脚本恢复临时工作副本，保存前后空 diff。

## 环境

- Docker 镜像 `geek-eda:xv6`（ID `sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`）
- xv6-riscv `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- QEMU 8.2.2、`riscv64-unknown-elf-gcc` 13.2.0、`gdb-multiarch` 15.1
- QEMU：`-machine virt -bios none -kernel kernel/kernel -m 128M -smp 1 -display none -serial pipe:<prefix> -monitor none -global virtio-mmio.force-legacy=false -drive file=fs.img,if=none,format=raw,id=x0 -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0`

## 运行

```bash
./run.sh
python3 verify_results.py results
```

`run.sh` 在容器内把 `/opt/xv6` 复制到 `/tmp/xv6-xo024`，确认 `git rev-parse HEAD` 与固定提交一致且工作区干净，应用 `xv6-trapcount.patch`、拷入 `user/trapstats.c`，构建 `kernel/kernel` 与 `fs.img`，随后用 `qemu_driver.py` 通过串口管道驱动一次完整会话：

1. 等待 shell 提示符，发送 `ls` 与 `cat README`；
2. 发送 `trapstats`，程序打印 `pre` 快照后进入用户态自旋循环；
3. 驱动在自旋期间发送 12 个 `\n`，每个字符都会触发 UART 输入中断；
4. 自旋结束后打印 `postspin` 快照，再以 `sbrklazy(4096)` 申请一页并写入首尾字节，触发一次 `scause=15` 缺页；
5. 打印 `post` 快照并退出，回到 shell；
6. 容器内恢复源码、清理构建产物，验证恢复后的 `git diff --exit-code` 为空。

`qemu_driver.py` 可通过 `--spin-chars`、`--spin-interval` 调整自旋窗口内的输入字符，其余参数一般不必改。

## 关键结果

以下是 `results/run1.log` 中三次快照的原始计数（`results/trapcnt.log` 为 `XO024_CNT` 行的原样摘录）。

| 计数器 | 分支含义 | `pre` | `postspin` | `post` |
|---|---|---|---:|---:|---:|
| `ut_ecall` | `usertrap()` `r_scause()==8` → `syscall()` | 883 | 947 | 1008 |
| `ut_dev1` | `usertrap()` `devintr()==1` | 0 | 24 | 24 |
| `ut_dev2` | `usertrap()` `devintr()==2` → `yield()` | 0 | 27 | 28 |
| `ut_vmfault` | `usertrap()` `vmfault()!=0` 消化懒页异常 | 0 | 0 | 1 |
| `ut_unexpected` | `usertrap()` 其它异常分支 | 0 | 0 | 0 |
| `ut_kill` | `usertrap()` `killed(p)` → `kexit(-1)` | 0 | 0 | 0 |
| `ut_ecall_killed` | 系统调用分支里 `killed(p)` | 0 | 0 | 0 |
| `kt_dev1` | `kerneltrap()` `devintr()==1` | 3532 | 4369 | 5220 |
| `kt_dev2` | `kerneltrap()` `devintr()==2` | 9 | 9 | 10 |
| `kt_yield` | `kerneltrap()` 定时器且 `myproc()!=0` → `yield()` | 8 | 9 | 9 |
| `kt_timer_noproc` | `kerneltrap()` 定时器且 `myproc()==0` | 1 | 1 | 1 |
| `kt_unknown` | `kerneltrap()` `devintr()==0`（panic 保护） | 0 | 0 | 0 |
| `dev_uart_irq` | `devintr()` PLIC 认领 `UART0_IRQ` | 3712 | 4598 | 5430 |
| `dev_virtio_irq` | `devintr()` PLIC 认领 `VIRTIO0_IRQ` | 57 | 57 | 57 |
| `dev_other_irq` | `devintr()` PLIC 认领其它 IRQ | 0 | 0 | 0 |

几点读表说明：

- 三个快照并非同一时刻的原子读数。程序每打印一行计数器就是一次 `write` 系统调用，`trapstats` 逐行输出会让 `ut_ecall` 与 `kt_dev1` 在读表间隙继续增长；`kt_dev1` 的大头来自控制台每输出一个字符触发一次 UART 发送中断（`kernel/uart.c` 的 `uartwrite()` 逐字符等待 THRE 中断），不是输入字符本身。
- `postspin - pre`：`ut_dev1` 0→24、`ut_dev2` 0→27，证明自旋窗口里的输入中断与定时器中断确实落在 U-mode 的 `usertrap()` 路径。12 个输入字符除 RX 中断外还伴随回显产生的 UART 中断，因此计数 24 不是字符数的 1:1。
- `post - postspin`：`ut_vmfault` 0→1，且 `ut_unexpected=0`、`ut_kill=0`，说明这次 `scause=15` 被 `vmfault()` 成功补页消化，没有走到杀进程分支。
- `kt_unknown` 全程为 0，因为 `devintr()==0` 会直接 `panic("kerneltrap")`，本实验不主动制造该路径。

## 文件

- `xv6-trapcount.patch`：对 `kernel/trap.c`、`kernel/defs.h`、`kernel/syscall.c`、`kernel/syscall.h`、`kernel/sysproc.c`、`user/user.h`、`user/usys.pl`、`Makefile` 的插桩补丁。
- `user-trapstats.c`：用户态测试程序 `trapstats`，读取 16 个计数器快照、自旋、触发懒页缺页。
- `qemu_driver.py`：串口管道驱动，负责等待提示符、发送命令与自旋期输入字符、保存完整串口日志。
- `experiment.sh`：容器内复制源码、打补丁、构建、运行、恢复与生成结果快照。
- `run.sh`：宿主机入口，记录环境并调用容器内 `experiment.sh`。
- `verify_results.py`：离线解析 `results/run1.log` 与 `results/trapcnt.log`，独立核对分支计数非零、快照顺序、跨计数器守恒关系、源码还原与环境记录（`ALL 66 CHECKS PASSED`）。
- `results/run1.log`：完整串口会话与程序输出。
- `results/trapcnt.log`：`XO024_CNT` 计数行摘录（48 行）。
- `results/environment.log`：宿主机与容器工具链版本、镜像 ID、固定提交与运行命令。
- `results/source-snapshot.txt`：插桩后的 `usertrap()`、`kerneltrap()`、`devintr()`、`syscall()` 与 `sys_trapcnt()` 源码快照。
- `results/restore-check.txt`：`/opt/xv6` 与临时工作副本在实验前后的 `git diff`/`git status` 检查结果。
- `results/upstream-before.diff`、`results/upstream-after.diff`：实验前后 `git diff --exit-code` 输出，均为 0 字节。
- `results/commit.txt`：固定提交号。
