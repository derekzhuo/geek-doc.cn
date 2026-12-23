# xv6 进程六态实测：struct proc 状态迁移追踪（UNUSED→USED→RUNNABLE→…→ZOMBIE→UNUSED）

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-proc-struct-state-machine.html

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`。补丁在 `kernel/proc.c` 里把所有 `p->state` 赋值收拢成一个 `setstate()` 包装，每次迁移写一条 `{seq, pid, old, new}` 记录到 128 项环形数组，并新增系统调用 `SYS_statetrace`（23）供用户探测程序重置、计数和读取记录。`stateprobe.c` 让父进程 fork 一个子进程：子进程写 ready 管道后阻塞在数据管道读上，父进程等待 20 个 tick 后写管道唤醒并 `wait()` 回收，最后打印子进程从 `UNUSED` 到 `UNUSED` 的 8 次状态迁移。

## 环境

- Docker 镜像 `geek-eda:xv6`（ID `sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`）
- xv6-riscv `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- QEMU 8.2.2、`riscv64-unknown-elf-gcc` 13.2.0、`gdb-multiarch` 15.1、Python 3.12.3
- QEMU：`-machine virt -bios none -kernel kernel/kernel -m 128M -smp 1 -display none -serial pipe:<prefix> -monitor none -global virtio-mmio.force-legacy=false -drive file=fs.img,if=none,format=raw,id=x0 -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0`

## 文件

| 文件 | 作用 |
|---|---|
| `xv6-statetrace.patch` | 9 个文件 126 行新增、11 行删除：`pstate_event` 与 `PSTRACE_MAX`、`pstracelock` 与 `pstrace_record()`/`pstrace_reset()`/`pstrace_count()`/`pstrace_copyout()`、`setstate()` 与 10 处调用点、`SYS_statetrace` 23 及注册、`user.h`/`usys.pl` 的 `statetrace` 封装、`Makefile` 加 `_stateprobe` |
| `stateprobe.c` | 用户探测程序：重置轨迹 → `fork()` 子进程 → 子进程写 ready 管道并阻塞 `read` → 父进程 `pause(20)` 后写管道唤醒 → `wait()` 回收 → 读取全量记录并只打印目标子进程的迁移 |
| `qemu_driver.py` | 串口管道驱动一次会话：等提示符 → `ls` → `stateprobe` → 等 `XO031_DONE` → 等提示符 → `echo xo031-session-end` |
| `experiment.sh` / `run.sh` | 容器内复制 `/opt/xv6` 到 `/tmp/xv6-xo031`、应用补丁、构建、驱动运行、恢复源码并记录前后空 diff |
| `verify_results.py` | 离线核对 107 项：补丁与探针 SHA-256、diffstat、源码快照关键行、8 次迁移顺序与编号、`waitstatus=7`、`XO031_DONE child_events=8`、run log 逐字包含探针行且无 panic、`qemu.err` 仅 SIGTERM、环境与恢复校验 |
| `summarize.py` | 读取 `results/state-probe-cp1.log`，输出 8 次迁移的紧凑摘要并调用 `verify_results.py` |
| `results/` | 原始串口日志、探针摘录、源码快照、环境与恢复校验 |

## 状态与迁移语义

`enum procstate { UNUSED, USED, SLEEPING, RUNNABLE, RUNNING, ZOMBIE }`，按数值依次为 0..5。插桩点与上游 `kernel/proc.c` 的赋值一一对应：

| 迁移 | 触发函数 | 语义 |
|---|---|---|
| UNUSED → USED | `allocproc()` | 找到空闲槽位、`allocpid()` 后占住槽位 |
| USED → UNUSED | `freeproc()` | 分配失败回滚或回收完成；先记 UNUSED 再清 `pid` |
| USED → RUNNABLE | `fork()`（及 `userinit()`） | 复制地址空间、trapframe、文件表完成后可被调度 |
| RUNNABLE → RUNNING | `scheduler()` | 选中该进程并切换到它的上下文 |
| RUNNING → RUNNABLE | `yield()` | 时钟节拍让出，仍可再次被调度 |
| RUNNING → SLEEPING | `sleep()` | `sleep_prepare()` 已登记通道且 `p->chan != 0`，换出到调度器 |
| SLEEPING → RUNNABLE | `wakeup()` / `kkill()` | 通道被唤醒或进程被杀，重新进入可运行队列 |
| RUNNING → ZOMBIE | `kexit()` | 退出并保留退出码与资源等待父进程回收 |
| ZOMBIE → UNUSED | `kwait()` 调 `freeproc()` | 父进程取走退出码后释放槽位与页表 |

`SYS_statetrace(op, addr)`：`op 100` 持 `pstracelock` 重置 `pstrace_n`/`pstrace_seq`；`op 200` 返回当前记录数（上限 128，满了之后不再追加）；`op 201` 在锁内拷到静态快照数组，再按 256 字节分块 `copyout(myproc()->pagetable, myproc()->sz, addr + off, ...)` 写回用户缓冲区，返回复制的记录数，失败返回 `-1`。记录结构 16 字节 `{int seq; int pid; int old; int new;}`。

## 运行

```bash
./run.sh
python3 verify_results.py results
python3 summarize.py results
```

## 关键结果

`results/state-probe-cp1.log`：

| 字段 | 值 |
|---|---|
| 总记录数 `n` | 89（含 shell、探测父进程与其他进程的迁移） |
| 目标子进程 `child` | 5 |
| 等待结果 `waitstatus` | 7（子进程 `exit(7)`） |
| 子进程迁移数 | 8，顺序为 UNUSED→USED→RUNNABLE→RUNNING→SLEEPING→RUNNABLE→RUNNING→ZOMBIE→UNUSED |

子进程在 `seq=5`（RUNNING→SLEEPING）之后、`seq=67`（SLEEPING→RUNNABLE）之前停睡了 62 条其他事件，说明 `pause(20)` 期间内核继续记录 shell 与父进程的调度往返，目标子进程一直保持 SLEEPING。8 条迁移的 `seq` 为 0、1、3、5、67、69、71、73，严格递增且全部小于 `n=89`。`verify_results.py` 输出 `ALL 107 CHECKS PASSED`。

## 限制

- 轨迹是 128 项固定数组，满了以后 `pstrace_record()` 不再追加；本实验 `n=89` 未满，跨长时间运行需要加大容量或改成逐条输出。
- 只跑 `-smp 1` 单核，没有覆盖多核并发写记录的竞争；`pstracelock` 保护了写入与快照，但多核下事件全局顺序会依赖锁获取顺序。
- `setstate()` 在 `p->lock` 持有期间调用 `pstrace_record()`，后者短暂获取 `pstracelock`；内核其他路径若反向先取 `pstracelock` 再取 `p->lock` 会形成锁序风险，当前补丁没有这种路径。
- 轨迹只记录状态值，不记录迁移所在 CPU、时间戳或调用者返回地址；要区分同一进程多次 RUNNABLE↔RUNNING 需要结合 `seq` 与日志中的其他打印。
