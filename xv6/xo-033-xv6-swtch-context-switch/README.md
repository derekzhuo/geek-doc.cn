# XO-033 xv6 swtch 汇编实测：14 存 14 取只换栈，gdb 跟住 24 次上下文切换

教程：https://geek-doc.cn/xv6/expert/xv6-swtch-context-switch.html

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`，`-smp 1`，QEMU `virt` 128 MiB，只读调试、不改内核源码。用 `riscv64-unknown-elf-objdump` 反汇编 `swtch`，再用 `gdb-multiarch 15.1` 经 QEMU gdbstub 附加到已起到 shell 提示符的客户机，在 `swtch` 入口 / 存完 / 取完 / 落地四处下断点，并在第二次会话里把 29 条指令逐条 `stepi` 走完。

## 实测要点

- swtch 静态布局：`0x800023b8` 起 29 条指令、`0x6a`（106）字节，14 条 `sd`（`ra`、`sp`、`s0`–`s11` 写到 `a0` 偏移 0/8/16…104）→ 14 条 `ld`（从 `a1` 同偏移读回）→ `ret`；其中 5 条是 2 字节压缩指令（`sd s0`、`sd s1`、`ld s0`、`ld s1`、`ret`）。源码行号：存 10–23 行，取 25–38 行，`ret` 40 行。
- 调用点只有两处：`scheduler()` 的 `proc.c:453 swtch(&c->context, &p->context)`（返回地址 `0x80001dd0`）与 `sched()` 的 `proc.c:495 swtch(&p->context, &mycpu()->context)`（返回地址 `0x80001e72`）；`allocproc()` 145–147 行把新进程 `context` 清零、`ra=forkret`（`0x80001914`）、`sp=p->kstack+4096`。
- run1（`gdb-swtch.gdb`）捕获 24 次切换 SW01–SW24：12 次 CPU→进程、12 次进程→CPU；每次切换落 4 个检查点。`old->context` 内存 14 个字与切换前 `ra/sp/s0–s11` 逐字相同、`LOADED` 的 14 个寄存器与 `new->context` 内存逐字相同。
- 切换类别：进程→CPU 的 12 次里，`SLEEPING`（state=2）进入调度器 2 次（SW02、SW06），`RUNNABLE`（state=3，yield）9 次（SW04、08、10、12、14、16、18、20、24），`ZOMBIE`（state=5，`ls` 退出）1 次（SW22）。Scheduler→进程 12 次中，SW03 是 fork 子进程首次被调度：`context.ra=0x80001914`（forkret）、`sp=0x3fffffa000`（kstack+PGSIZE）、`s0–s11` 全 0（`memset` 痕迹）；其余 11 次落回 `0x80001e72`。
- 栈分离：所有 CPU→进程切换前 `sp=0x80008810`（`stack0` 区间内），切回 CPU 后恢复的 `sp` 恒为 `0x80008810`；proc1（pid 2，sh）的 `sp` 全落在 `0x3fffffb000`–`0x3fffffc000`，proc2（pid 3，sh→ls）全落在 `0x3fffff9000`–`0x3fffffa000`。`a0`/`a1` 在 `swtch` 中不被改写，落地后仍分别抱着 old/new context 指针（`cpus[0].context=0x8000f9c0`、`proc[1].context=0x8000ff80`、`proc[2].context=0x800100e8`）。
- 退出不再返回：SW22 把 ZOMBIE 的 `ls` 上下文存进 `proc[2].context` 后落回 scheduler（`0x80001dd0`），其后日志里其 context 地址再未被加载；随后 SW23 调度回父进程 sh。xv6 里不存在进程→进程的直接切换，每次都是进程→调度器、调度器→进程交替。
- run2（`gdb-swtch-step.gdb`）单步 29 步 STEP 00–29：STEP 00–14 的 14 个寄存器与入口一致，STEP 14 停在第一条 `ld ra`（`0x800023ec`），`oldmem` 等于入口寄存器；STEP 15 执行 `ld sp` 后到 STEP 16 `sp` 从 `0x80008810` 变为 `0x3fffffbeb0`；STEP 28 停在 `ret`（`0x80002420`）时 14 个寄存器已全部等于 `newmem`；STEP 29 `ret` 落地 `pc=0x80001e72`、`sp=0x3fffffbeb0`、`ra=0x80001e72`。
- `verify_results.py` 离线校验 555 项全过：`checks=555 passed=555 errors=0`。

## 复现

```bash
./run.sh
python3 verify_results.py results
```

`run.sh` 末尾本身已调用一次 `verify_results.py`；单独再跑一遍得到同样结果：`checks=555 passed=555 errors=0`。

## 文件

- `gdb-swtch.gdb`：GDB 批处理脚本（`swtch` 入口/Saved/Loaded 三断点 + `forkret`/`scheduler+0x82`/`sched+0x70` 三个静态落地断点，每次切换打印 ENTRY / SAVED / LOADED / LANDING 四行，最多 80 次或 ZOMBIE 切换后 2 次停止）
- `gdb-swtch-step.gdb`：单步脚本（`break swtch` 后 `stepi` 29 步，打印每步 `pc` 与 14 个寄存器，STEP 00 附 `a0/a1/newmem`、STEP 14 附 `oldmem`）
- `experiment.sh` / `run.sh`：容器内构建基线内核、反汇编 `swtch` 与调用者、生成源码快照、串口 FIFO 驱动两次 QEMU + GDB 会话、还原校验与离线校验入口
- `verify_results.py`：离线校验（基线与环境、符号与调用者反汇编、`swtch` 反汇编与源码、run1 四检查点结构/类别/栈区间/保存恢复证明、run2 29 步单步、交叉一致性）
- `results/`：`run1.log`（24 次切换四检查点）、`run2.log`（29 步单步）、`swtch-disassembly.txt`（29 条指令）、`callers-disassembly.txt`（scheduler/sched/yield/sleep/forkret 反汇编）、`source-snapshot.txt`（`swtch.S`/`proc.h`/`proc.c`/`defs.h` 带行号快照）、`kernel-symbols.txt`、`serial-run1.log`、`serial-run2.log`（串口启动 + `ls` + 二次提示符）、`environment.log`、`restore-check.txt`、`summary.log`、`verification.log`（与 `summary.log` 同内容）、`commit.txt`、`upstream-before.diff`/`upstream-after.diff`（均为 0 字节）
