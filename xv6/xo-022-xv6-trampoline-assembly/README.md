# XO-022 xv6 trampoline 汇编精读：uservec、userret 与内核入口分叉

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`，`-smp 1`，QEMU `virt` 128 MiB，只读调试、不改内核源码。用 `gdb-multiarch 15.1` 经 QEMU gdbstub 附加到已起到 shell 提示符的客户机，逐条单步 `kernel/trampoline.S` 的全部 83 条指令，记录 `uservec` 44 步、`userret` 38 步加一次 `sret` 的真实寄存器与 CSR 流转：

- 静态布局：`trampoline` 与 `uservec` 同址 `0x80006000`，`userret` 在 `+0x9c`（`0x8000609c`）；两段合计 83 条指令 292 字节，其中各 10 条 2 字节压缩指令（`uservec` 156 字节、`userret` 136 字节）；`uservec` 有 31 条 `sd`（30 条通用寄存器 + 经 `t0` 写 `a0`）与 4 条 `ld`（`sp`/`tp`/`t0`/`t1`），`userret` 有 31 条 `ld`（30 条 + 恢复 `a0`）与结尾 `sret`。
- 内核态入口的分叉：附加时停在 `scheduler+158`（`cpus[0].proc` 为 NULL、`satp=0x8000000000087fff` 内核页表、`stvec=0x80005570`）。下一个时钟中断直接进 `kernelvec`（`scause=0x8000000000000005`、`sstatus=0x200000120` 的 SPP=1、`sp=0x80008810` 仍在 `stack0`），既不换栈也不经过 `trampoline`。
- 返回路径（控制台输入唤醒 `read` 后）：`prepare_return` 入口 `stvec` 仍是 `kernelvec`、`sepc=0x80001df0`/`scause=0x…9` 是内核态 trap 留下的残值；`trapframe->epc=0xc4c`。到 `userret` 入口 `a0=0x8000000000087f41`（用户页表 satp）、`stvec=0x3ffffff000`、`sstatus=0x200000020`（SPP=0、SPIE=1、SIE=0）、`trapframe->kernel_sp/kernel_trap/kernel_hartid` 分别为 `0x3fffffc000`/`0x8000259a`/`0`。`userret` 第 3 步 `csrw satp,a0` 切到用户页表，第 7 步 `slli` 拼出 `TRAPFRAME=0x3fffffe000`，第 9 步 `ld sp,48(a0)` 把 `sp` 从内核栈 `0x3fffffc000` 换成用户栈 `0x4f10`，第 38 步 `ld a0,112(a0)` 恢复 `a0=1`（`read` 返回值），`sret` 落到 `0xc4c` 后 `sstatus=0x200000022`（SIE=1）。
- 陷入路径（`sh` 的下一次 `read`）：`uservec` 入口 `pc=0x3ffffff000`、`sepc=0xc48`、`scause=8`、`sstatus=0x200000020`（SPP=0、SIE=0）、`a7=5`、`a0=0`、`a1=0x4f1f`、`a2=1`，`sscratch=0`（上次陷入保存的 `a0=0`）。44 步单步：`csrw sscratch,a0` 保存用户 `a0`；`li a0,TRAPFRAME` 展开为 `lui/addiw/slli` 3 条指令得到 `0x3fffffe000`；30 条 `sd` 存完通用寄存器后 `csrr t0,sscratch` 把 `t0` 从用户垃圾值 `0x505050505050505` 换成 `0` 再 `sd t0,112(a0)` 补上 `a0`；`ld sp,8(a0)` 换到内核栈 `0x3fffffc000`、`ld tp,32(a0)` 取 hartid 0、`ld t0,16(a0)` 取 `usertrap=0x8000259a`、`ld t1,0(a0)` 取内核 satp；`sfence.vma; csrw satp,t1; sfence.vma` 三连后第 42 步 `satp` 变回 `0x8000000000087fff`；第 44 步 `c.jalr t0`（反汇编记为 `jalr t0`）跳到 `usertrap`，并把返回地址 `ra` 留成 `0x3ffffff09c`（`userret`）。
- `usertrap` 入口：`sp=0x3fffffc000`、`tp=0`、`satp` 内核、`a0=0x3fffffe000`（TRAPFRAME）、`stvec` 尚未改（还是 `0x3ffffff000`），返回栈帧指向 `0x3ffffff09c`；到本次 `prepare_return` 入口 `stvec` 已变回 `0x80005570`（`usertrap` 开头 `w_stvec(kernelvec)`），`sstatus=0x200000022`（SIE=1）。

`verify_results.py` 离线校验 186 项全过。

## 复现

```bash
./run.sh
python3 verify_results.py results
```

`run.sh` 末尾本身已调用一次 `verify_results.py`；单独再跑一遍得到同样结果：`checks=186 passed=186 errors=0`。

## 文件

- `gdb-trampoline.gdb`：GDB 批处理脚本（静态反汇编、`kernelvec` 断点、`prepare_return`/`userret`/`uservec`/`usertrap` 断点与逐条 `stepi` 轨迹）
- `experiment.sh` / `run.sh`：容器内构建基线内核、串口 FIFO 驱动、附加 GDB、还原校验与离线校验入口
- `verify_results.py`：离线校验（基线与环境、符号布局、反汇编计数、十组 CHECK 检查点、交叉一致性）
- `results/`：`run1.log`（GDB 完整会话）、`trampoline-disassembly.txt`（83 条指令反汇编）、`serial-run1.log`（串口：启动、`ls` 与二次提示符）、`source-snapshot.txt`（`trampoline.S`/`kernelvec.S`/`trap.c`/`proc.h`/`memlayout.h` 快照）、`environment.log`、`kernel-symbols.txt`、`restore-check.txt`、`summary.log`、`verification.log`（与 `summary.log` 同内容）、`commit.txt`、`upstream-before.diff`/`upstream-after.diff`（均为 0 字节）

教程：https://geek-doc.cn/xv6/expert/xv6-trampoline-assembly.html
