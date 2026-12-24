# XO-023 xv6 陷入寄存器实测：stvec、sscratch、sepc/scause/stval 的填充时机

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`，`-smp 1`，QEMU `virt` 128 MiB，只读调试、不改内核源码。用 `gdb-multiarch 15.1` 经 QEMU gdbstub 附加到已起到 shell 提示符的客户机，在一次 `read` 返回后的下一次 `ecall` 前后与随后四次陷入里打印 CSR 实测值，共 16 个 CHECK 段落（CHECK 0–15）：

- 起点与内核态对照：附加时停在 `scheduler+158`，`stvec=0x80005570`（kernelvec）、`sscratch=0`、`sepc=0x80001df0`、`scause=0x8000000000000005`（时钟中断）、`sstatus=0x200000020`；下一个时钟中断进 `kernelvec`（`sstatus=0x200000120`，SPP=1），`sp` 仍在 `stack0`，`sscratch` 与 `stval` 保持 0，说明内核态陷入不经过蹦床页也不动 `sscratch`。
- 回程的 CSR 残值：控制台输入唤醒 `read` 后，`prepare_return` 入口 `stvec=0x80005570`、`sepc=0x80001df0`、`scause=0x8000000000000009`（内核态 trap 残值）而 `trapframe->epc=0xc4c`；到 `userret` 入口 `stvec=0x3ffffff000`、`sepc=0xc4c`、`scause` 仍是 `0x9`，`a0=0x8000000000087f41` 是用户页表 satp。单步 38 条到 `sret`（`0x3ffffff120`）后落在 `0xc4c`：`sepc=0xc4c`、`scause=0x8000000000000009` 原样保留，`sstatus=0x200000022`、`sscratch=0`。
- ecall 前后：用户态 `0xc48` 处 `ecall` 前 `stvec=0x3ffffff000`、`sstatus=0x200000022`、`sepc=0xc4c`、`scause=0x8000000000000009`、`sscratch=0`、`a7=5`、`a0=0`；执行后硬件把 `pc` 送到 `stvec=0x3ffffff000`，`sepc=0xc48`（`ecall` 本身地址）、`scause=8`、`stval=0`、`sstatus=0x200000020`（SPP=0、SPIE=1、SIE=0），`stvec` 与 `sscratch` 没被硬件改，`a0`、`a7` 也保持原值。
- 连续四次陷入的 `uservec` 入口日志：`read`（`sepc=0xc48`、`a7=0x5`、`a0=0`）、`fork`（`sepc=0xc28`、`a7=0x1`、`a0=0`）、`wait`（`sepc=0xc38`、`a7=0x3`、`a0=0`）、`sbrk`（`sepc=0xcb8`、`a7=0xc`、`a0=0x10000`，`satp=0x8000000000087f54`、`sp=0x4e20` 是 fork 后子进程）。第四个是第一个 `a0` 非零的系统调用。
- sscratch 的实测用途：xv6 里 `sscratch` 不是内核栈指针（内核栈来自 `trapframe->kernel_sp` 的 `ld sp,8(a0)`），只做用户 `a0` 的临时交换。`sbrk` 入口 `sscratch=0`，`uservec` 第一条 `csrw sscratch,a0` 后变成 `0x10000`；`li a0,TRAPFRAME` 三条之后 `t0` 仍是 `0x505050505050505`，`csrr t0,sscratch` 得 `t0=0x10000`，`sd t0,112(a0)` 把 `trapframe->a0` 槽从 `0` 写成 `0x10000`。
- 陷入深处到回程：`usertrap` 入口 `stvec` 仍是 `0x3ffffff000`、`sepc=0xcb8`、`scause=8`、`sscratch=0x10000` 原样留在内核里；`prepare_return` 入口 `stvec` 已变回 `0x80005570`、`sepc=0xcb8` 尚未重写、`sscratch` 仍为 `0x10000`；到 `userret` 入口 `stvec=0x3ffffff000`、`sepc=0xcbc`（`prepare_return` 末尾用 `w_sepc(p->trapframe->epc)` 写 `sepc`，`trapframe->epc` 由 `usertrap` 把 `sepc` 加 4 得到）、`scause=8`、`a0=0x8000000000087f54`。

`verify_results.py` 离线校验 214 项全过。

## 复现

```bash
./run.sh
python3 verify_results.py results
```

`run.sh` 末尾本身已调用一次 `verify_results.py`；单独再跑一遍得到同样结果：`checks=214 passed=214 errors=0`。

## 文件

- `gdb-csr.gdb`：GDB 批处理脚本（静态检查、`kernelvec` 断点、`prepare_return`/`userret`/`usertrap` 断点、38 步 `userret` 单步、`ecall` 前后与 `uservec` 四次入口日志、`sscratch` 交换三步）
- `experiment.sh` / `run.sh`：容器内构建基线内核、串口 FIFO 驱动、附加 GDB、还原校验与离线校验入口
- `verify_results.py`：离线校验（基线与环境、符号与反汇编、16 个 CHECK 段落、交叉一致性）
- `results/`：`run1.log`（GDB 完整会话）、`trampoline-disassembly.txt`（83 条指令反汇编）、`serial-run1.log`（串口：启动、`ls` 与二次提示符）、`source-snapshot.txt`（`trampoline.S`/`kernelvec.S`/`trap.c`/`proc.h`/`memlayout.h` 快照）、`environment.log`、`kernel-symbols.txt`、`restore-check.txt`、`summary.log`、`verification.log`（与 `summary.log` 同内容）、`commit.txt`、`upstream-before.diff`/`upstream-after.diff`（均为 0 字节）

教程：https://geek-doc.cn/xv6/intermediate/xv6-stvec-sscratch-registers.html
