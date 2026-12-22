# xv6 陷入机制往返实测（GDB 单步）

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-trap-overview-privilege.html

在 QEMU `virt` 上启动未修改的 xv6-riscv，用 `gdb-multiarch` 连接 QEMU gdbstub，在 `TRAMPOLINE` 高地址处设置断点，单步观察用户态陷入到内核态再返回用户态的完整一次往返：

- 硬件陷入后的现场：`stvec`、`sepc`、`scause`、`stval`、`sstatus`、`satp` 以及用户通用寄存器；
- `trampoline.S` 的 `uservec` 如何把通用寄存器保存进 `TRAPFRAME`、用 `sscratch` 暂存用户 `a0`、从陷阱帧取出内核栈与内核页表并切到 `satp`；
- `usertrap()` 与 `prepare_return()` 的 C 处理与返回准备（`stvec`、`sstatus`、`sepc` 的改写）；
- `userret` 如何切回用户页表、恢复通用寄存器，最后由 `sret` 回到用户 PC。

实验只读取目标状态，不修改内核源码；两次会话分别截获 `read`（`SYS_read`，`a7=5`）与 `exec`（`SYS_exec`，`a7=7`）系统调用。

## 环境

- Docker 镜像 `geek-eda:xv6`（ID `sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`）
- xv6-riscv `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- QEMU 8.2.2、`riscv64-unknown-elf-gcc` 13.2.0、`gdb-multiarch` 15.1
- QEMU：`-machine virt -bios none -m 128M -smp 1 -serial pipe:/tmp/xo021-serial-<run> -monitor none -s`（`-s` 打开 1234 端口 gdbstub）

## 运行

```bash
./run.sh
python3 verify_results.py results
```

`run.sh` 在容器内复制 `/opt/xv6` 到 `/tmp/xv6-xo021`，干净重建内核与 `fs.img`，启动 QEMU 并等待 shell 提示符，然后依次运行 `gdb-trap.gdb`（run1）与 `gdb-exec.gdb`（run2）。完整 GDB 记录在 `results/run1.log`、`results/run2.log`，串口输出在 `results/serial-run1.log`、`results/serial-run2.log`。随包保存的 `results/` 是本次实测记录。

## 关键结果

| 观察点 | run1（read） | run2（exec） |
|---|---|---|
| 陷入入口 `uservec` | `pc=0x3ffffff000`，`stvec=0x3ffffff000` | 同左 |
| 硬件保存的 `sepc` | `0xc48`（ecall 指令处） | `0xc68` |
| `scause` / `stval` | `0x8` / `0x0` | `0x8` / `0x0` |
| `sstatus`（陷入后） | `0x200000020`（SPP=0） | 同左 |
| 用户 `satp` | `0x8000000000087f41` | `0x8000000000087f54` |
| `sscratch`（进入前 → csrw 后） | `0x0` → `0x0`（`a0` 为 0） | `0x10000` → `0x2020`（`a0` 为路径指针） |
| 内核 `satp` | `0x8000000000087fff` | 同左 |
| `kernel_sp` | `0x3fffffc000`（`p->kstack=0x3fffffb000`） | `0x3fffffa000` |
| `kernel_trap` | `0x8000259a`（`usertrap`） | 同左 |
| `prepare_return` 后 `sepc` | `0xc4c`（`epc+4`） | `0x26c`（`exec` 写入的新入口） |
| 返回时 `userret` 的 `a0` | `0x8000000000087f41` | `0x8000000000087f25`（`exec` 新建页表） |
| `sret` 后用户 `pc` / `a0` | `0xc4c` / `1`（`read` 返回值） | `0x26c` / `1`（`argc`） |

run2 的 `prepare_return` 入口处，`sepc` 为 `0x80001df0`、`scause` 为 `0x8000000000000009`：`sys_exec` 期间发生的内核态中断改写了这两个 CSR，但用户 `epc` 早已存入 `trapframe->epc`（`0x26c`），`prepare_return` 最后从陷阱帧重新写回 `sepc`。

## 文件

- `gdb-trap.gdb`：run1 的 GDB 命令文件（25 个检查点，逐条指令走完 uservec 与 userret）。
- `gdb-exec.gdb`：run2 的 GDB 命令文件（按 `$a7 == 7` 条件拦截 exec 陷入）。
- `experiment.sh`：容器内构建、串口管道与两次 GDB 会话的驱动脚本。
- `verify_results.py`：对保存的日志做 70 项核对（`ALL 70 CHECKS PASSED`）。
- `results/`：本次原始输出（`run1.log`、`run2.log`、串口日志、构建环境、符号表、trampoline 页反汇编、源码快照，以及前后均为空的 `upstream-before.diff`/`upstream-after.diff`）。
