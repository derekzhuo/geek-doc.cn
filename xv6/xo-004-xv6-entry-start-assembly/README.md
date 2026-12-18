# xv6 `_entry` 到 `main` 启动实验

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-entry-start-assembly.html

在固定版本的 xv6-riscv 上观察每个 hart 的启动栈、M 态 CSR 配置，以及 `mret` 进入 `main()` 前后的状态。实验只读取寄存器和反汇编，不修改内核源码。

## 环境

- Docker 与已有镜像 `geek-eda:xv6`
- xv6-riscv：`fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- QEMU 8.2.2、`riscv64-unknown-elf-gcc` 13.2.0、`gdb-multiarch` 15.1
- QEMU 使用 `-bios none` 与 `-machine virt -m 128M`，不经过默认 OpenSBI 启动路径

镜像可按 [`../xo-001-xv6-lab-env-docker-setup/`](../xo-001-xv6-lab-env-docker-setup) 构建。换用其他 xv6 或编译器版本后，`main`、`start`、`stack0` 的地址可能变化，不能直接复用本目录中的绝对地址断点。

## 运行

```bash
./run.sh
```

脚本把 `/opt/xv6` 复制到容器内的临时目录，执行增量构建，随后进行两次 GDB 会话和一次正常启动检查。结果写入 `results/`，不会修改 `/opt/xv6`。

也可以单独核对已保存日志：

```bash
python3 verify_results.py results
```

本次实测末行：

```text
ALL 19 CHECKS PASSED
```

## 主要结果

本次链接的符号地址为：

| 符号 | 地址 |
|---|---|
| `_entry` | `0x80000000` |
| `start` | `0x80000054` |
| `main` | `0x80000e2e` |
| `stack0` | `0x80007890` |

`stack0` 的大小为 `0x8000`，即 8 个 4096 字节栈槽。双核启动时，hart 0 的 `mhartid=0`、`sp=0x80008890`，hart 1 的 `mhartid=1`、`sp=0x80009890`，分别对应 `stack0+4096` 与 `stack0+8192`。

单核会话中的关键 CSR 如下：

| 检查点 | 实测值 |
|---|---|
| `mstatus.MPP=S` 后 | `mstatus=0xa00000800` |
| `mepc=main` 后 | `mepc=0x80000e2e` |
| `satp` | 整个 `start()` 与 `main()` 入口均为 `0` |
| `medeleg=0xffff` 后的读回值 | `0xbfff` |
| `mideleg=0xffff` 后的读回值 | `0x3666` |
| `sie` / `mie` | `0x220` / `0x220` |
| `pmpaddr0` / `pmpcfg0` | `0x3fffffffffffff` / `0xf` |
| `timerinit()` 后 `menvcfg` | `0xa000000000000000` |
| `mcounteren` | `0x2` |
| `mret` 前 | `pc=0x800000c6`，`mstatus=0xa00000800` |
| `mret` 后停在 `main` | `pc=0x80000e2e`，`mstatus=0xa00000080` |

`medeleg` 与 `mideleg` 的读回值说明，源码写入 `0xffff` 不等于 QEMU 会实现并保留所有位。上述值是当前 QEMU `virt` 与该版本的实测结果，不应套用到其他平台。

GDB 15.1 的寄存器名表不接受 `stimecmp`，因此本实验没有给出它的数值；`start.c` 中 `stimecmp = time + 1000000` 的写入由源码和反汇编确认。GDB 输出也没有独立的当前特权级字段，进入 S 态的依据是 `mstatus.MPP=S`、`mepc=main`、执行 `mret` 后停在 `main`，以及 `mstatus.MPP` 按指令语义变为 0。调试器在 `main` 仍可读取 M 态 CSR，不代表 S 态代码有权直接执行这些 CSR 读指令。

正常启动检查进入 `init: starting sh`，执行 `ls` 后能看到 `README`。QEMU 由 `timeout` 主动结束，启动日志末尾的 `timeout_rc=124` 是预期结果。

## 文件

- `gdb-entry.gdb`：按本构建的指令地址设置检查点，记录 `mret` 前后状态。
- `gdb-harts.gdb`：观察两个 hart 的栈顶与 `mhartid`。
- `verify_results.py`：核对提交、栈布局、关键 CSR 和启动结果。
- `results/`：原始 GDB 会话、反汇编、源码摘录、符号表与启动日志。
