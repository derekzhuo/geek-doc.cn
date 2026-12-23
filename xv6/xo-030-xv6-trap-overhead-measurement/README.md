# xv6 三类陷入开销实测：ecall、定时器中断与 UART 设备中断

**对应教程**：https://geek-doc.cn/xv6/expert/xv6-trap-overhead-measurement.html

固定提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，镜像 `geek-eda:xv6`。补丁只做插桩：新增系统调用 `SYS_trapcost`（23）读写 8 组陷入周期计数，放开 `mcounteren`/`scounteren` 的 CY、TM、IR 三位，在 `usertrap()`、`kerneltrap()`、`devintr()` 及其三个中断处理函数体内用 `r_rdcycle()` 计时；用户探针 `costprobe.c` 在 `-smp 1 / 2 / 4` 三种配置下实测 `getpid()` 系统调用往返、定时器中断和 UART 输入中断的周期量级。

## 环境

- Docker 镜像 `geek-eda:xv6`（ID `sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`）
- xv6-riscv `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- QEMU 8.2.2、`riscv64-unknown-elf-gcc` 13.2.0、`gdb-multiarch` 15.1、Python 3.12.3
- QEMU：`-machine virt -bios none -kernel kernel/kernel -m 128M -smp 1|2|4 -display none -serial pipe:<prefix> -monitor none -global virtio-mmio.force-legacy=false -drive file=fs.img,if=none,format=raw,id=x0 -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0`

## 文件

| 文件 | 作用 |
|---|---|
| `xv6-trapcost.patch` | 9 个文件 124 行新增、4 行删除：`SYS_trapcost` 23、`trap_stats[32]` 与 `trapstatlock`、`trap_record()`、`trap_stats_reset()`/`trap_stats_snapshot()`、`usertrap`/`kerneltrap`/`devintr` 插桩、`r_rdcycle()`/`w_scounteren()`、`timerinit()` 打开 `mcounteren\|7` 并写 `scounteren=7`、`user.h`/`usys.pl` 的 `trapcost` 封装 |
| `costprobe.c` | 用户探针：A 阶段 20000 次 `rdcycle` 基线 + 20000 次 `getpid()` 往返与内核 usertrap 区间；B 阶段空转约 3 s 测定时器中断；C 阶段空转约 3 s 期间驱动经串口注入 16 个小写字母加换行，测 UART 设备中断，再用 `read(0,…,1)` 收完 17 字节避免残留命令 |
| `qemu_driver.py` | 串口管道驱动一次会话：等提示符 → `ls` → `costprobe` → 等 `XO030_UART_READY` → 每 0.1 s 发 1 字节共 16 字母后发 `\n` → 等 `XO030_DONE` → 等提示符 → `echo xo030-session-end` |
| `experiment.sh` / `run.sh` | 容器内复制 `/opt/xv6` 到 `/tmp/xv6-xo030`、应用补丁、构建、按 `smp=1,2,4` 三轮驱动、恢复源码并记录前后空 diff |
| `verify_results.py` | 离线核对 248 项：6 类数据标签（8 条 `XO030_` 记录）齐全、`bad=0`、每个探针行逐字出现在 raw log、`hart N starting` 数量 = `smp-1`、只出现 SIGTERM 退出行、计数与 hex 关系（`k_count==20000`、timer `ut+kt==clock`、`uart_count==2*got`、`virtio==0`、cp1 `kt==0`、cp2/cp4 `kt>0` 且随核数增长、cp1 `extra==0`、cp2/cp4 `extra>0`）、补丁与探针 SHA-256、快照关键字、环境与恢复校验 |
| `summarize.py` | 读取 `results/cost-probe-cp{1,2,4}.log`，按阶段打印每轮一行均值摘要（每行 < 100 列） |
| `results/` | 原始日志、探针摘录、快照、环境与恢复校验 |

## 陷入计数组与 `SYS_trapcost(op, addr)`

`trap_stats[32]` 每 4 个字一组 `{count, sum, min, max}`：

| 组基址 | 含义 | 计时区间 |
|---|---|---|
| 0 | ecall in `usertrap` | `usertrap()` 入口到 `prepare_return()` 后（排除 `a7==SYS_trapcost` 的自身调用） |
| 4 | timer in `usertrap` | `usertrap()` 入口到 `yield()` 前 |
| 8 | timer in `kerneltrap` | `kerneltrap()` 入口到 `yield()` 前 |
| 12 | device in `usertrap` | `usertrap()` 入口到 `prepare_return()` 后 |
| 16 | device in `kerneltrap` | `kerneltrap()` 入口到恢复 `sepc`/`sstatus` 后 |
| 20 | `uartintr()` 函数体 | 调用前后 `r_rdcycle()` |
| 24 | `virtio_disk_intr()` 函数体 | 调用前后 `r_rdcycle()` |
| 28 | `clockintr()` 函数体 | 调用前后 `r_rdcycle()` |

`op 100` 在 `trapstatlock` 下清零 32 个字；`op 200` 持锁拷贝 32 个字到局部数组后 `copyout(p->pagetable, p->sz, addr, (char *)tmp, sizeof(tmp))`，保证用户读到的是一次一致快照；`op 0..31` 读单个字；越界返回 `-1`。

## 运行

```bash
./run.sh
python3 verify_results.py results
python3 summarize.py results
```

`run.sh` 在容器内把 `/opt/xv6` 复制到 `/tmp/xv6-xo030`，确认固定提交且工作区干净，应用补丁并拷入 `user/costprobe.c`，`make clean` 后构建 `kernel/kernel` 与 `fs.img`；三轮跑完后 `git checkout -- .`、删掉 `user/costprobe.c`，验证临时副本与 `/opt/xv6` 前后 `git diff --exit-code` 均为空（`results/upstream-before.diff`、`upstream-after.diff` 均 0 字节）。

## 关键结果

以下数字均取自 `results/cost-probe-cp{1,2,4}.log`（单位：cycle；平均值为 `sum/count` 四舍五入到 0.1；方括号为 `min, max`）。

### 1. `rdcycle` 基线与 20000 次 `getpid()` 往返

| smp | 基线 `rdcycle` 配对均值 | 基线 min / max | 用户侧往返均值 | 内核 usertrap 均值 | 用户侧 − 内核 | 内核 min / max |
|---|---|---|---|---|---|---|
| 1 | 424.0 | 354 / 190934 | 96687.8 | 40265.3 | 56422.6 | 26586 / 1667270 |
| 2 | 405.2 | 360 / 71280 | 89704.1 | 37099.0 | 52605.0 | 26400 / 1318786 |
| 4 | 407.7 | 338 / 220948 | 88483.8 | 36822.4 | 51661.4 | 26124 / 1779572 |

三轮 `k_count=0x4E20`（20000）、`bad=0`；用户侧区间 `[62684, 2147334]`、`[62600, 1379092]`、`[61878, 2229172]`。一次空系统调用 `getpid()` 往返约 8.8~9.7 万 cycle，内核从 `usertrap()` 入口到返回前的区间约 3.7~4.0 万 cycle，差值约 5.2~5.6 万 cycle 落在用户态 `ecall` 进入、`sret` 返回与两次 `rdcycle` 之间。

### 2. 定时器中断（用户态空转约 3 s，B 阶段）

| smp | ticks | ut 次数 | ut 均值 [min, max] | kt 次数 | kt 均值 [min, max] | clockintr 次数 | clockintr 均值 [min, max] |
|---|---|---|---|---|---|---|---|
| 1 | 30 | 30 | 388068.1 [279780, 657012] | 0 | 0 | 30 | 335560.7 [240676, 599772] |
| 2 | 29 | 30 | 544441.7 [213490, 977868] | 30 | 134297.1 [30452, 264338] | 60 | 298576.6 [11268, 903482] |
| 4 | 30 | 30 | 658386.3 [46420, 1621714] | 90 | 120584.3 [15088, 705860] | 120 | 197658.7 [5588, 1558792] |

`ut+kt` 与 `clockintr` 调用次数严格相等（30、60、120）：每颗 hart 每次时钟中断都直接走 `devintr()` 里的 `clockintr()`，但只有当前 hart 正跑用户态时计为 `usertrap` timer（固定 30 次），其余 hart 在核内空转被时钟打断则走 `kerneltrap`（0、30、90 次）。`clockintr()` 函数体本身均值约 20~34 万 cycle。

### 3. UART 设备中断（用户态空转约 3 s 期间注入 16 字母 + 换行）

| smp | got | dev ut 次数 | dev ut 均值 [min, max] | dev kt 次数 | dev kt 均值 [min, max] | uartintr 次数 | uartintr 均值 [min, max] | virtio |
|---|---|---|---|---|---|---|---|---|
| 1 | 17 | 34 | 553994.8 [249882, 1542410] | 0 | 0 | 34 | 429025.0 [202810, 1371412] | 0 |
| 2 | 17 | 14 | 312878.7 [64554, 1043816] | 33 | 1108865.5 [336958, 2924234] | 34 | 968179.0 [311100, 2805364] | 0 |
| 4 | 17 | 11 | 649280.0 [68452, 2727362] | 48 | 1500623.0 [31000, 5247136] | 34 | 1618543.9 [443426, 4850080] | 0 |

`uartintr` 被调用 34 次 = 17 字节 × 2：每个输入字符触发一次接收中断，`consoleintr` 回显一个字符又触发一次发送完成中断；末尾 `\n` 才唤醒 `consoleread`，因此探针先空转 3 s 收计数、退出前再一次性 `read` 17 字节。`virtio_count=0` 说明空转与串口往返期间没有磁盘中断。设备陷入总数（dev ut + dev kt）为 34、47、59，与 `uartintr` 调用数 34 的差分别为 0、13、25：三轮日志均无 `unexpected interrupt` 和 panic，进入 `devintr()` 的 PLIC（Platform-Level Interrupt Controller，平台级中断控制器）分支后 `plic_claim()` 返回 0 时函数仍返回 1（计为一次 dev 陷入但不进任何外设分支），这部分未归属陷入随核数增加，明细见 `cost-probe-cp*.log` 原行。

`verify_results.py` 对上述关系逐项断言，输出 `ALL 248 CHECKS PASSED`。

## 结果文件

- `results/run-cp{1,2,4}.log`：三轮完整 QEMU 串口会话（含 `ls` 与 `echo xo030-session-end`）
- `results/cost-probe-cp{1,2,4}.log`：每轮 `XO030` 记录原样摘录
- `results/source-snapshot.txt`：补丁/探针 SHA-256、9 文件 diffstat、`timerinit`/`riscv.h`/`syscall.c`/`sysproc.c`/`trap.c`/`Makefile`/`user.h`/`usys.pl` 源码摘录
- `results/environment.log`、`results/commit.txt`、`results/restore-check.txt`
- `results/upstream-before.diff`、`results/upstream-after.diff`：均为 0 字节
- `results/run-cp{1,2,4}.qemu.err`：仅 QEMU 收到 SIGTERM 的退出提示

## 限制

- TCG（Tiny Code Generator，动态翻译引擎）模式下 `cycle` CSR（Control and Status Register，控制与状态寄存器）是模拟计数值，绝对值只用于同一次运行内的相对比较；每个周期数包含 QEMU 翻译块执行与宿主机调度抖动，单次 `max` 可被调度放大到数十万 cycle，判断量级看 `sum/count` 与 `min/max` 一起读。
- 每轮只做一次重置—空转—快照，不是多次重复的统计分布；`smp=1/2/4` 是三次独立启动，跨轮比较的是同一量级而非严格对照。
- 设备中断组含 `devintr()` 里的计时边界与多核 `kerneltrap` 路径，无法把每个 dev 陷入一一归因到具体外设；只按 `uartintr`/`virtio_disk_intr`/`clockintr` 函数体计数与 `virtio_count=0` 做约束。
- 只覆盖本提交（`fa2ddcb7ca87`）的陷入路径与 virt 机配 128 MiB 内存的配置；未测 PLIC 其他 IRQ（Interrupt Request，中断请求）来源、未测 SMP（Symmetric Multiprocessing，对称多处理）下的 IPI（Inter-Processor Interrupt，核间中断）或软中断（该提交无此类路径）。
