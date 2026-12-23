# xv6 trampoline 与 trapframe 双地址空间同址映射实测

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-trampoline-trapframe-mapping.html

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`。只加一个只读系统调用 `ptprobe(op, va)` 和一个用户探针 `ptprobe.c`，不做任何页表修改；把内核页表、父进程和两个子进程用户页表中 `TRAMPOLINE`、`TRAPFRAME`、内核栈与 guard 页的叶子 PTE 原样读回，再用用户态访问验证权限位。

## 环境

- Docker 镜像 `geek-eda:xv6`（ID `sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`）
- xv6-riscv `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- QEMU 8.2.2、`riscv64-unknown-elf-gcc` 13.2.0、`gdb-multiarch` 15.1
- QEMU：`-machine virt -bios none -kernel kernel/kernel -m 128M -smp 1 -display none -serial pipe:/tmp/xo015-ser -monitor none -global virtio-mmio.force-legacy=false -drive file=fs.img,if=none,format=raw,id=x0 -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0`

## 文件

| 文件 | 作用 |
|---|---|
| `xv6-ptprobe.patch` | 在 `Makefile` 加 `$U/_ptprobe\`，注册 `SYS_ptprobe`（23），在 `kernel/sysproc.c` 增加只读 `sys_ptprobe()` |
| `ptprobe.c` | 探针程序：打印 meta、用户/内核页表 PTE，fork 子进程比较，做三次越权读和一次合法读写 |
| `qemu_driver.py` | 串口管道驱动一次会话：等提示符 → `ls` → `ptprobe` → 等 `XO015_DONE` → `echo xo015-session-end` |
| `experiment.sh` / `run.sh` | 容器内复制 `/opt/xv6`、应用补丁、构建、跑会话、恢复源码并记录前后空 diff |
| `verify_results.py` | 离线核对 389 项：PTE 位域解码、PA 重算、权限、跨进程同页/异页、guard 页、故障与恢复状态 |
| `results/` | 原始日志、符号表、环境、快照与恢复校验 |

`sys_ptprobe(op, va)` 的只读语义：

| op | 返回 |
|---|---|
| 0 | 当前进程用户页表中 `va` 的叶子 PTE（`va >= MAXVA` 或未页对齐返回 -1，无效返回 0） |
| 1 | 内核页表 `kernel_pagetable` 中 `va` 的叶子 PTE（同样边界） |
| 2–7 | `p->trapframe`、`p->kstack`、`p->sz`、`p->pagetable`、`kernel_pagetable`、`trampoline` 符号地址 |
| 8 | `p->pid` |

补丁不修改 `walk()`、`mappages()`、`proc_pagetable()`、`kvmmake()` 或任何陷入路径，只读取现有页表与字段。

## 运行

```bash
./run.sh
python3 verify_results.py results
```

`run.sh` 在容器内把 `/opt/xv6` 复制到 `/tmp/xv6-xo015`，确认固定提交且工作区干净，应用补丁并拷入 `user/ptprobe.c`，`make clean` 后构建 `kernel/kernel` 与 `fs.img`；结束后 `git checkout -- .`、删掉 `user/ptprobe.c`，验证临时副本与 `/opt/xv6` 前后 `git diff --exit-code` 均为空（`results/upstream-before.diff`、`upstream-after.diff` 均 0 字节）。

## 关键结果

### 1. 三个进程都映射同一张 trampoline 物理页

`results/kernel-symbols.txt` 给出 `trampoline` 与 `uservec` 均为 `0x80006000`，`userret` 为 `0x8000609c`，都在同一 4 KiB 页内。

| 进程（pid） | 页表 | `TRAMPOLINE` VA 的 PTE | PA | 权限位（低 5 位） |
|---|---|---|---|---|
| parent(4) | user | `0x2000184B` | `0x80006000` | V\|R\|X，U=0、W=0 |
| parent(4) | kernel | `0x2000184B` | `0x80006000` | V\|R\|X，U=0、W=0 |
| child1(5) | user | `0x2000184B` | `0x80006000` | V\|R\|X，U=0、W=0 |
| child2(6) | user | `0x2000184B` | `0x80006000` | V\|R\|X，U=0、W=0 |

六个 PTE（3 个进程的用户页表 + 内核页表 + 两个子进程用户页表的内核侧读数）全部指向 `0x80006000`，等于 `trampoline` 符号地址；内核页表同时还在低地址 `0x80006000` 用恒等映射指向同一页（PTE `0x2000180B`，V\|R\|X）。

### 2. TRAPFRAME 只映射在用户页表，内核页表该 VA 为空

| 进程（pid） | `p->trapframe` PA | 用户页表 `TRAPFRAME` PTE → PA | 权限 | 内核页表 `TRAPFRAME` VA |
|---|---|---|---|---|
| parent(4) | `0x87F25000` | `0x21FC94C7` → `0x87F25000` | V\|R\|W，U=0、X=0 | PTE `0x0`（未映射） |
| child1(5) | `0x87F32000` | `0x21FCC8C7` → `0x87F32000` | V\|R\|W，U=0、X=0 | PTE `0x0` |
| child2(6) | `0x87F24000` | `0x21FC90C7` → `0x87F24000` | V\|R\|W，U=0、X=0 | PTE `0x0` |

三个进程的 `TRAPFRAME` VA 相同（`0x3fffffe000`），各自映射到自己的 `trapframe` 物理页；内核页表里这个 VA 是未映射空洞。内核通过直接映射访问 trapframe：例如 parent 的 `0x87F25000` 在内核页表中 PTE 为 `0x21FC94C7`（V\|R\|W，PA 等于 VA）。

### 3. 用户栈 guard page 与内核栈 guard 空洞

| 位置 | 页表 | PTE | 权限 |
|---|---|---|---|
| 用户栈 guard `0x2000`（`sz=0x4000`） | user | `0x21FD1007` | V\|R\|W，U=0 |
| 用户栈顶 `0x3000` | user | `0x21FD1CD7` | V\|R\|W\|U |
| 数据/bss 页 `0x1000` | user | `0x21FD1417` | V\|R\|W\|U |
| 文本页 `0x0` | user | `0x21FCD85B` | V\|R\|X\|U |
| `KSTACK(0)=0x3fffffd000` | kernel | `0x21FE64C7` | V\|R\|W，U=0 |
| `KSTACK(1)=0x3fffffb000` | kernel | `0x21FE60C7` | V\|R\|W，U=0 |
| guard `0x3fffffc000` / `0x3fffffa000` | kernel/user | `0x0` | 未映射 |
| parent 内核栈 `0x3fffff9000` | kernel | `0x21FE5CC7` | V\|R\|W，U=0 |
| parent 内核栈两侧 `0x3fffff8000` / `0x3fffffa000` | kernel | `0x0` | 未映射 |

用户栈最低页由 `uvmclear()` 清掉 `PTE_U` 但保留 `PTE_V`，所以它在用户页表里仍是有效映射、却被用户态拒绝；内核栈按 `KSTACK(p)=TRAMPOLINE-((p+1)*2*PGSIZE)` 每两页放一页栈，栈上下相邻页在内核页表里保持未映射。

### 4. 用户态越权访问的原样结果

| 子进程（pid） | 动作 | 内核输出 | 父进程 wait |
|---|---|---|---|
| f_trapframe(7) | 读 `0x3fffffe000` | `scause 0xd`，`stval=0x3fffffe000`，`sepc=0x5c` | status `-1` |
| f_trampoline(8) | 读 `0x3ffffff000` | `scause 0xd`，`stval=0x3ffffff000`，`sepc=0x5c` | status `-1` |
| f_guard(9) | 读 guard `0x2000` | `scause 0xd`，`stval=0x2000`，`sepc=0x5c` | status `-1` |
| c_valid(10) | 合法栈读写 | 无异常 | status `0`，读回 `0x1122334455667788` 写回 `0x1122334455667789` |

`ptprobe.log` 是 `run1.log` 中 68 行 `XO015` 记录的原样摘录；`verify_results.py` 逐项核对 PTE 位域、PA、进程间关系、故障 pid/stval 与恢复状态，输出 `ALL 389 CHECKS PASSED`。

## 结果文件

- `results/run1.log`：完整 QEMU 串口会话（107 行）
- `results/ptprobe.log`：`XO015` 记录摘录（68 行）
- `results/kernel-symbols.txt`：`trampoline`、`uservec`、`userret` 符号地址
- `results/source-snapshot.txt`：补丁/程序 SHA-256、修改的 6 个文件 diffstat、源码片段、`marker_buf` 地址
- `results/environment.log`、`results/commit.txt`、`results/restore-check.txt`
- `results/upstream-before.diff`、`results/upstream-after.diff`：均为 0 字节
- `results/run1.qemu.err`：仅 QEMU 收到 SIGTERM 的退出提示

## 限制

- 单核 `-smp 1`、128 MiB 内存、TCG 模式；只覆盖本提交的 `proc_pagetable()`/`kvmmake()` 布局，槽位与物理页地址随内核堆状态变化，验证器只断言关系与公式而不写死 PID/PA。
- `ptprobe` 只读页表，不验证 TLB 失效后的时序，也不测量陷入延迟；`TRAMPOLINE` 的切换过程由 `uservec`/`userret` 源码与 trap 系列已有实验覆盖。
- `flags` 列包含页表项的 A/D 位，随页面是否被访问变化，验证器按低 5 位判权限并单独校验打印位。
