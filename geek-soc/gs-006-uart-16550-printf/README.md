# GS-006：16550 UART 与裸机最小 printf

对应教程：https://geek-doc.cn/soc-qemu/geek-soc-uart-16550-printf.html

在 GS-005 的 MMIO 窗口槽 `0x1000`（即 `0x101000`）挂上 QEMU 的 16550A 模型（`serial-mm`，regshift 0、小端、polled），裸机最小 printf 走 LSR bit5（THRE）轮询发送。串口实打与 gdbstub 断点双证据齐全。

## 文件

- `gs006-uart-serial-mm.patch`：基于 GS-005 `hw/riscv/geek_soc.c` 的增量补丁——`serial_hd(0)` 存在时以 prio 1 把 `serial-mm` 挂进窗口槽 0x1000。
- `firmware/start.S`：设栈（0x87fffff0）后调 `main`。
- `firmware/uart.c`：`uart_init`（IER=0 / LCR=0x03 8N1 / FCR=0x07 FIFO）、`uart_putc`（noinline，保证 gdbstub 断点落在真实执行路径）、`tprintf`（%s %c %d %u %x %X %p %%，freestanding stdarg）。
- `firmware/main.c`：打四行格式化输出后写 finisher 受控退出（退出码 66，与 GS-004 契约一致）。
- `Makefile`：`riscv64-elf-gcc` `-march=rv64ima -mabi=lp64 -mcmodel=medany -mno-relax -ffreestanding -nostdlib`，`build/firmware.{elf,bin,dis}`。
- `run_serial.py`：`--mode red|green` 串口采证。红态（GS-005 二进制）固件卡死在 LSR 轮询、无输出；绿态 `file:` 后端实打 154 字节并退出码 66。
- `gdbstub_uart.py`：QEMU `-gdb tcp::1234 -S` + `riscv64-elf-gdb -batch`，在 `tprintf` 与 `uart_putc` 双断点处停住，`a0=0x47`（'G'）即发送字符。
- `results/red-no-uart.log`：红测——init 序列进 filler（IER/LCR/FCR 写、LSR 读回 0），798 条 LOG_UNIMP，QEMU 不退出。
- `results/green-serial.log`：绿测——printf 四行实打 + 退出码 66。
- `results/gdbstub-uart-putc.log`：gdbstub 双断点实录。
- `results/mtree-with-uart.log`：`info mtree` 显示 `0000000000101000-0000000000101007 (prio 1, i/o): serial`。

## 复现

先按 GS-001～GS-005 准备源码树与补丁，然后：

```bash
patch -p1 < /path/to/gs006-uart-serial-mm.patch
ninja -C build qemu-system-riscv64
cd /path/to/gs-006-uart-16550-printf && make
python3 run_serial.py --qemu <build>/qemu-system-riscv64 --firmware build/firmware.bin --mode green
python3 gdbstub_uart.py --qemu <build>/qemu-system-riscv64 --firmware build/firmware.elf
```

红测把 `--qemu` 换成只含 GS-005 补丁的二进制跑 `--mode red`；预期 `GS006_SERIAL_RED_OK`（卡死证据）。

## 实测环境

- 宿主：macOS / x86_64；QEMU 11.1.2；riscv64-elf-gcc 16.2.0 / binutils 2.47.20260726 / riscv64-elf-gdb 16.3；Python 3，仅标准库。
- 已知坑：`tprintf` 与 `uart_putc` 同 TU 时 GCC 会把发送循环内联进 `tprintf`，独立符号断点永不命中——`uart_putc` 加 `noinline` 后 gdbstub 断点才落在真实 THR 路径上。
