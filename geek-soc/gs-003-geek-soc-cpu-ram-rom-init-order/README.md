# GS-003：CPU、RAM、ROM 与固件入口

对应教程：https://geek-doc.cn/soc-qemu/geek-soc-cpu-ram-rom-init-order.html

这个实验包在 GS-002 的 `geek_soc64` 机器骨架上增加一个 RV64 hart、128 MiB RAM 和 4 KiB 启动 ROM。它验证的不只是“设备对象已创建”，还包括复位 PC、ROM 跳转数据、固件加载地址，以及裸机程序实际执行后写入 RAM 的标记。

## 地址布局

| 区域 | 起始地址 | 大小或范围 |
|---|---:|---|
| 启动 ROM | `0x1000` | `0x1000` 字节 |
| RAM | `0x80000000` | 默认 128 MiB |
| 固件标记 | `0x80010000` | 24 字节：magic、mhartid、首指令 PC |

ROM 中前六条指令由 `riscv_setup_rom_reset_vec()` 写入。RV64 下，`0x1018` 的 64 位数据是固件入口，`0x1020` 是 FDT 地址；本实验不构造 FDT，因此后者为 0。

## 文件

- `gs003-cpu-ram-rom.patch`：基于 GS-002 `hw/riscv/geek_soc.c` 的增量补丁。
- `firmware/start.S`：不依赖栈、UART、中断或 FDT 的最小裸机程序。
- `firmware/link.ld`：可通过 `firmware_start` 改变链接地址。
- `Makefile`：生成入口为 `0x80000000` 的 raw binary，以及入口为 `0x80000100` 的 ELF。
- `qtest_boot.py`：仅使用 Python 标准库，通过 QMP/HMP 和 qtest 检查 CPU、PC、ROM、RAM 与执行标记。
- `run.sh`：依次验证 raw、ELF 和 `-bios none` 三种情况。
- `results/red-before-init.log`：GS-002 空实现上的失败记录，`red_exit_code=1`。
- `results/build-green.log`：加入初始化代码后的增量构建记录。
- `results/green-raw.log`：raw 固件从 `0x80000000` 启动并执行的完整记录。
- `results/green-elf.log`：ELF 入口 `0x80000100` 覆盖默认加载地址的完整记录。
- `results/green-bios-none.log`：不加载固件时的 ROM/RAM 检查，不声称客户机程序已执行。
- `results/firmware-disassembly.log`：裸机程序的实际反汇编与符号地址。

## 应用补丁

先按 GS-001 准备 QEMU 11.1.2 与 `riscv64-softmmu` 构建目录，再应用 GS-002 补丁并完成一次构建。随后在 QEMU 源码树根目录执行：

```bash
patch -p1 < /path/to/gs003-cpu-ram-rom.patch
ninja -C build -j4 qemu-system-riscv64
```

如果尚未应用 GS-002，本补丁无法单独创建 `hw/riscv/geek_soc.c`。

## 编译固件并运行

需要 GNU RISC-V 交叉汇编、链接和 objcopy。实验使用 `riscv64-elf-` 前缀；其他发行版可通过 `PREFIX` 指定自己的工具链前缀。

```bash
make firmware
QEMU=/path/to/qemu-11.1.2/build/qemu-system-riscv64 bash run.sh
```

也可以单独运行 raw 用例：

```bash
python3 qtest_boot.py \
  --qemu /path/to/qemu-system-riscv64 \
  --firmware build/firmware.bin \
  --expected-entry 0x80000000
```

ELF 用例把 `--firmware` 换成 `build/firmware-elf.elf`，把预期入口换成 `0x80000100`。只检查 `-bios none` 时使用：

```bash
python3 qtest_boot.py \
  --qemu /path/to/qemu-system-riscv64 \
  --bios-none \
  --expected-entry 0x80000000
```

成功输出包含以下关键行：

```text
[reset] pc=0x0000000000001000
[PASS] ROM reset vector branches to 0x80000000
[guest] mhartid=0 auipc_pc=0x0000000080000000
[PASS] bare firmware executed its first instruction and wrote RAM
[PASS] stopped PC=0x8000002e remains in firmware
GS003_BOOT_PASS mode=firmware entry=0x80000000 reset_pc=0x1000
```

测试使用 `-accel tcg -S` 启动，QMP `cont` 后才开始执行客户机。qtest 负责读写物理内存，QMP/HMP 负责读取真实寄存器和控制运行；它不是 `-accel qtest` 的单步执行测试。固件写完标记后在原地循环，因此测试通过 QMP `stop` 取得最终 PC，再用 `quit` 正常退出。

## 修复前失败复现

先反向应用 GS-003 补丁并重新构建，使机器回到 GS-002 空实现：

```bash
cd qemu-11.1.2
patch -R -p1 < /path/to/gs003-cpu-ram-rom.patch
ninja -C build -j4 qemu-system-riscv64
python3 /path/to/qtest_boot.py \
  --qemu build/qemu-system-riscv64 \
  --firmware /path/to/build/firmware.bin \
  --expected-entry 0x80000000
```

此时 QMP 返回空 CPU 列表，脚本在访问内存前以 1 退出：

```text
[qmp] query-cpus-fast: []
[qmp] CPU count=0
GS003_BOOT_FAIL expected one CPU before memory checks, got 0
```

重新应用补丁并构建即可恢复。反向应用前请确认 `geek_soc.c` 没有其他未保存改动。

## 实测环境

- 日期：2026-12-18。
- 宿主：macOS 26.5.2 / x86_64。
- QEMU：11.1.2，Apple clang 21.0.0。
- 固件工具：GNU Binutils 2.47.20260726。
- Python：3.15.2，仅使用标准库。
- raw、ELF、`-bios none` 三个用例均正常退出，QEMU 返回码为 0。

公开日志把本机主目录替换为 `$HOME`，随机 socket 路径统一为 `/tmp/gs003/`；命令输出、寄存器值、内存值和退出码没有改写。
