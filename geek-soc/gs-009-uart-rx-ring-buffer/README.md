# GS-009 · geek-soc64 UART RX 中断与 256 字节环形缓冲

配套站点文章：`/soc-qemu/geek-soc-uart-rx-ring-buffer.md`（M3 v0.4 中断底座第三张卡）。

本目录沿用 GS-008 的 QEMU 源码树、SiFive PLIC 补丁（`gs008-plic-claim-complete.patch`）、16550 socket chardev 注入方式与 finisher 退出码 66；GS-009 不修改机器侧 QEMU 代码，红→绿→溢出的差异全在裸机固件与压测节奏。

## 目录结构

| 路径 | 说明 |
|---|---|
| `firmware/start.S` | 栈初始化、直接模式 M trap 向量、192 字节 trap frame、`gs009_sentinel_probe` 上下文哨兵探针 |
| `firmware/main.c` | 红/绿/溢出三种模式的固件主体：环形缓冲、PLIC claim/complete、ISR 排空 RBR、回显与断言 |
| `firmware/uart.c`、`uart.h` | 16550 基址 `0x101000`、RBR/THR/IER/IIR/LSR 与裸机 `tprintf` |
| `firmware/plic.c`、`plic.h` | SiFive PLIC 基址 `0x10a000`，IRQ 3，`priority[3]=0x10a00c`、`pending=0x10a010`、`enable_M=0x10a020`、`threshold_M=0x10b000`、`claim/complete_M=0x10b004` |
| `firmware/link.ld` | VMA = LMA = `0x80000000` 的 load-and-run 链接脚本 |
| `Makefile` | 编译 `firmware.bin`（绿）、`firmware-red.bin`（红）、`firmware-overflow.bin`（溢出）与反汇编 |
| `run_ring.py` | TCP socket chardev 字符注入、回显逐字节比对与日志断言，`--mode red\|green\|overflow\|all` |
| `results/` | `red.log`、`green.log`、`overflow.log`、`run1.log`、`build-firmware.log` |

## 环形缓冲布局与索引判定

```text
ring[256] : volatile uint8_t，字节槽位 0..255
head      : volatile uint32_t，ISR 生产者计数（单调递增）
tail      : volatile uint32_t，主循环消费者计数（单调递增）
MASK      : 0xff，实际槽位 = 计数 & MASK（2 的幂免去取模除法）
CAPACITY  : 256，满判据 (head - tail) == CAPACITY；空判据 head == tail
```

`head` 与 `tail` 保存的是**不取模**的 32 位单调计数，只有访问数组时才做 `& 0xff`。这样「空」与「满」不会撞在同一组索引值上，直接比较差值即可；差值同时就是当前占用字节数。ISR 写入 `ring[head & MASK]` 后加 `fence rw,rw` 再递增 `head`（发布），主循环读完槽位后加 `fence rw,rw` 再递增 `tail`（消费），在 RISC-V 弱内存序下保证数据与索引的可见顺序。单 hart 上 32 位对齐的 volatile 读写不可拆分；最终排空阶段先 `csrc mie, 0x800` 关外部中断，把生产者与消费者严格错开。

`head - tail == CAPACITY` 时 ISR 不写数组，只做 `overflow++` 并丢弃该字节；因此 `head` 只统计真正入环的字节，丢字节数 = `rx_total - (head_at_start - tail_at_start)`，与 `overflow` 精确相等。

## trap 上下文保存清单

`trap_entry` 压入 192 字节 trap frame，保存并恢复：

- 调用者保存（caller-saved）寄存器：`ra`、`gp`、`t0`～`t6`、`a0`～`a7`，共 18 个；中断可以在任意指令边界打断主循环，这些寄存器里可能装着主循环正在用的中间值，不存不恢复就会在 `mret` 后被 ISR 改坏。
- `-O2` 代码实际占用的被调用者保存（callee-saved）寄存器：`s0`～`s3`；虽然 ABI 约定 ISR 自己负责保存，但 C 编译器在等待/排空循环里会把计数与指针放进 `s0`～`s3`，因此一并纳入 trap frame。
- CSR：`mepc`（偏移 168）、`mcause`（偏移 176）、`mstatus`（偏移 184）。`trap_handler(frame)` 把 `frame[21..23]` 与直接 CSR 读回值比对，并在返回前用 `csrw mepc, t0` 显式恢复 `mepc`。**外部中断的 `mepc` 指向被打断的待执行指令，不能像同步异常那样加 4**。

`gs009_sentinel_probe()` 给上述 19 个通用寄存器装入互不相同的 64 位哨兵值，在 60000 条 `nop` 的纯窗口里等真实 UART RX 中断落入，再逐个比对恢复值；返回 `sentinel_fail=0` 才算上下文保存通过。

## 压测参数与实测数值

字符序列按 `pattern(i) = 'A' + (i % 26)` 生成，主机经 TCP socket chardev 注入；QEMU 16550 接收 FIFO 为 16 字节、触发级别 ITL=1，FIFO 满时通过 `serial_can_receive()` 反压 chardev，因此主机字节不会在硬件 FIFO 层被悄悄丢掉，`uart_oe=0`。固件把回显原始字节夹在 `GS009_ECHO_START` / `GS009_ECHO_END` 之间，脚本逐字节与 `pattern()` 比对。

| 模式 | 固件 | 注入 / 消费节奏 | 关键实测（`results/*.log`） |
|---|---|---|---|
| 红 `red` | `firmware-red.bin`：关 RX IRQ、16 字节轮询缓冲、无溢出计数 | 一次注入 64 字节，超出 16 的直接丢弃 | `rx_total=64 stored=16 lost=48 overflow=0 overflow_tracked=0`、`GS009_RING_FAIL` + `GS009_RING_RED_OK`、exit 66 |
| 绿 `green` | `firmware.bin`：PLIC IRQ 3 ISR + 256 字节环，主循环实时排空回显 | 200 字节按 16 字节/块、2 ms 间隔注入 | `rx_total=200 echoed=200 lost=0 overflow_cnt=0 mismatch=0 ring head=200 tail=200`、`csr_match=1 sentinel_fail=0`、回显 200 字节逐字节一致、`GS009_RING_PASS`、exit 66 |
| 溢出 `overflow` | `firmware-overflow.bin`：同样 ISR/环，主循环冻结到 `rx_total==384` 才开始消费 | 一次注入 384 字节（> 256 容量） | `rx_total=384 head=256 tail=256 echoed=256 lost=128 overflow_cnt=128 overflow_at_rx=257 ring_guard_ok=1 mismatch=0 uart_oe=0`、回显 256 字节逐字节一致、`GS009_RING_PASS`、exit 66 |

三轮均为 `mcause=0x800000000000000b`、`claim=3`、`-d unimp` 0 行、退出码 66。`ext_traps` 在 66～244 之间波动是正常的：一次 trap 里 ISR 会把当时 16550 FIFO 中的多个字节全部排空，所以陷入次数少于字符数，且随 TCG 调度节奏变化；计数、丢字节与回显内容则完全确定。

## 复跑

前置：QEMU 11.1.2 源码树应用 GS-002～GS-008 补丁（含 `gs008-plic-claim-complete.patch`）并构建出 `qemu-system-riscv64`。本实验只换固件，不换 QEMU 二进制。

```sh
make
python3 run_ring.py --qemu "$QEMU" --mode all     # 依次红、绿、溢出
python3 run_ring.py --qemu "$QEMU" --mode red
python3 run_ring.py --qemu "$QEMU" --mode green
python3 run_ring.py --qemu "$QEMU" --mode overflow
```

脚本会把临时路径、QEMU 绝对路径与 `$HOME` 替换成 `$TMP` / `$QEMU` / `$HOME` 后再输出到日志。

## 已知边界

- 只覆盖 M 模式单 hart、16550 接收中断 IRQ 3 与软件环形缓冲；未验证中断嵌套、抢占阈值、`mideleg` 委托或多源并发。
- `ring` 容量固定 256 字节，满时丢弃新字节而不覆盖旧字节（丢失新数据的策略）；生产环境若期望丢弃最旧数据，需要改变 tail 推进策略并重新定义溢出语义。
- 16550 的 FIFO 超时中断（CTI）、波特率误差与硬件流控未建模；`uart_oe=0` 仅说明本实验条件下 QEMU 16550 接收 FIFO 没有溢出，不代表真实串口线速下不会溢出。
- 绿测注入按 2 ms 分块是压测节奏选择，不是驱动正确性的必要条件；溢出模式通过冻结主消费让 backlog 必然填满，属于确定性断言构造。
