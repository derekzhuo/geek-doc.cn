# xv6 GDB 内核调试实验

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-gdb-kernel-debug.html

在 QEMU `virt` 上启动未修改的 xv6-riscv，通过 QEMU gdbstub 连接 `gdb-multiarch`，观察 `main` 断点、`next` 与 `stepi` 的边界、当前进程的 `proc` 结构，以及 `sys_read` 的系统调用参数。实验只读取目标状态，不修改内核源码。

## 环境

- 已有 Docker 镜像 `geek-eda:xv6`
- xv6-riscv：`fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- QEMU 8.2.2、`riscv64-unknown-elf-gcc` 13.2.0、`gdb-multiarch` 15.1
- QEMU 使用 `-bios none -m 128M -smp 1 -s -S`，挂载 xv6 的 `fs.img`
- GDB 命令文件使用 `target remote 127.0.0.1:1234`

单核用于固定 `cpus[0].proc` 与当前 hart 的对应关系。换成多核后，应先通过 `tp` 和 `info threads` 确认当前 hart，再选择对应的 `cpus[n].proc`，不能继续把 `cpus[0]` 当成所有断点的当前进程。

## 运行

```bash
./run.sh
```

脚本复制 `/opt/xv6` 到容器内的 `/tmp/xv6-xo008`，干净重建内核和文件系统，启动 QEMU，再以批处理方式运行 GDB。完整终端记录写入 `results/run1.log`，原始 GDB 输出、串口和 QEMU 日志留在 `results/`；原始运行日志不纳入版本管理。

也可以只核对已经保存的记录：

```bash
python3 verify_results.py results
```

本次实测末行：

```text
ALL 21 CHECKS PASSED
```

## 关键结果

`kernel/syscall.h` 将 `SYS_read` 定义为 5。在 `syscall` 入口按 `trapframe->a7 == 5` 设置条件断点，命中时当前进程为 `sh`：

| 观察项 | 本次值 |
|---|---|
| `cpus[0].proc` | `0x8000ff20` |
| `pid` / `name` | `2` / `sh` |
| `trapframe->a7` | `5` |
| `trapframe->a0` | `0`，文件描述符 |
| `trapframe->a1` | `0x4f1f`，用户缓冲区地址 |
| `trapframe->a2` | `1`，读取长度 |
| `sepc` / `scause` | `0xc48` / `0x8` |
| `trapframe->epc` | `0xc4c`，`usertrap` 已加 4 的返回地址 |
| `p->state` | `RUNNING`，枚举值 4 |
| `p->sz` | `0x5000`，即 20480 字节 |
| `p->pagetable` | `0x87f41000` |
| `p->trapframe` | `0x87f55000` |
| `p->ofile[0]` | `0x8001fab8`，类型 `FD_DEVICE`，枚举值 3 |

继续到 `sys_read` 后，`argaddr(1, &p)` 与 `argint(2, &n)` 分别取出 `p=0x4f1f`、`n=1`。这里的参数来自当前进程的陷阱帧，不是 `sys_read(void)` 的 C 形参。函数入口处的 `a0` 是 `0x8000ff20`，不能把它解释成用户传入的文件描述符。

`next` 在 `-O -ggdb` 构建中按源码行推进，但一行可能包含多条指令或函数调用；`stepi` 按指令推进，并会跟随 `jal` 进入目标函数。日志同时保留了执行前后的 `pc` 和反汇编，便于区分源码行位置与真实指令边界。

## 文件

- `gdb-kernel.gdb`：连接、断点、单步、进程和系统调用观察命令。
- `experiment.sh`：容器内构建、启动 QEMU、运行 GDB 和保存日志。
- `verify_results.py`：核对提交、断点、进程字段、系统调用参数和 shell 状态。
- `results/run1.log`：带命令头的完整 GDB 会话。
- `results/source-snapshot.txt`：本次使用的 `proc`、trapframe、参数获取和 `sys_read` 源码。
- `results/sys_read-disassembly.txt`：`sys_read` 的真实指令布局。
- `results/kernel-symbols.txt`：本次 ELF 的关键符号地址。
