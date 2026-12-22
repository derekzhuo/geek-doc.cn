# Cortex-M 最小固件 coredump：串口导出与主机解析

**对应教程**：https://geek-doc.cn/firmware/intermediate/firmware-min-coredump-format.html

这个实验在 QEMU `lm3s6965evb` 的 Cortex-M3 上执行未定义指令，在异常入口保存寄存器和栈现场，再由固件自己打包成可校验的二进制 coredump。转储经 PL011 UART0 以十六进制文本输出，主机端使用 Python 标准库完成提取、长度检查、CRC32 校验、栈帧一致性检查和地址符号化。

实验不依赖 ELF core、Linux 进程机制或 semihosting，也不需要实体开发板。

## 目录

- `src/main.c`：UART、CRC32、小端打包、栈边界检查、故障注入和 RAM 摘要；
- `src/fault_entry.S`：HardFault / UsageFault 共用入口，在 C 函数序言前保存帧指针与 EXC_RETURN；
- `src/startup.S`：向量表、复位入口以及 `.data` / `.bss` 初始化；
- `link.ld`：Flash、SRAM、栈顶和段布局；
- `coredump_parse.py`：主机解析器，只使用 Python 标准库，`addr2line` 为可选外部工具；
- `scripts/qemu_run.py`：运行 QEMU 并等待 `FWP5_DONE`；
- `scripts/negative_test.py`：单字节改动、截断、错误 magic、错误长度和短头部五组拒绝测试；
- `scripts/summarize_sizes.py`：汇总三组配置的真实体积；
- `results/`：运行日志、二进制转储、解析 JSON、体积表和反汇编。

## 环境

本次结果使用：

- macOS 26.5.2（Darwin 25.5.0 x86_64）；
- `arm-none-eabi-gcc` 16.2.0；
- GNU addr2line / objdump 2.47.20260726；
- QEMU 11.1.2；
- Python 3.15.2。

## 复现

```bash
./run.sh
```

脚本会依次编译并运行三种配置：

| 配置 | 栈快照 | RAM 摘要 | 总长度 |
|---|---:|---:|---:|
| `stack128-ram0` | 128 B | 0 B | 264 B |
| `stack256-ram0` | 256 B | 0 B | 392 B |
| `stack128-ram64` | 128 B | 64 B | 328 B |

如果交叉工具链不在 `PATH`，`run.sh` 会在 `/usr/local/bin` 存在时自动加入；安装在其他位置时，请先把 `arm-none-eabi-gcc` 和 `arm-none-eabi-addr2line` 所在目录加入 `PATH`。单独执行 `make` 时可以用 `CROSS` 指定工具链前缀。QEMU 不在 `PATH` 时设置 `QEMU_BIN=/path/to/qemu-system-arm`。

单独解析已经保存的二进制：

```bash
python3 coredump_parse.py \
  --file results/dumps/stack128-ram64.bin \
  --elf build/stack128-ram64.elf
```

从串口日志中提取第三份转储（下标从 0 开始）：

```bash
python3 coredump_parse.py \
  --log results/run1.log --index 2 \
  --elf build/stack128-ram64.elf \
  --out /tmp/fwp5.bin --json /tmp/fwp5.json
```

只验证格式、不做符号化时，去掉 `--elf` 即可。`--no-stack-scan` 可关闭栈中奇数代码地址的候选返回地址扫描。

## 二进制布局

所有多字节整数均为小端，长度单位为字节。

- `0x00..0x3F`：64 B 固定头，包含 magic `FWP5`、版本、头部长度、总长度、标志、异常号、EXC_RETURN、帧指针、栈范围、RAM 范围与 CRC、镜像 ID、寄存器块偏移和任务栈边界；
- `0x40..0x7F`：64 B 寄存器块，依次为 R0、R1、R2、R3、R12、异常前 SP、异常帧 LR、PC、xPSR、MSP、PSP、CFSR、HFSR、MMFAR、BFAR、SHCSR；
- `0x80` 开始：先存放 `stack_len` 字节栈快照，再存放 `ram_len` 字节 RAM 摘要；
- 数据区之后：4 B 整包 CRC32 和 4 B 结束标记 `END5`。

整包 CRC32 覆盖从文件开头到 CRC 字段之前的全部字节；RAM 摘要另有独立 CRC32。这里的 CRC 使用 IEEE 多项式，只用于发现传输或存储中的意外变化，不提供认证、加密或恶意篡改防护。

## 结果与边界

本次实验中，UsageFault 的 `CFSR=0x00010000`，表示执行了未定义指令；`EXC_RETURN=0xFFFFFFFD` 表示异常前使用 PSP。解析器恢复出的 PC 为 `0x268`，对应 `trigger_usage_fault`，LR 为 `0x2A5`，清除 Thumb 位后可由同一次构建的 ELF 映射到 `stack_stage_b`。256 B 栈快照还包含上一层调用留下的 `0x2EB`，可映射到 `stack_stage_a`。

四种损坏样本和一个短头部样本均被拒绝：

```text
CRC_MISMATCH
TRUNCATED
BAD_MAGIC
LENGTH_MISMATCH
TRUNCATED_HEADER
```

栈扫描只寻找奇数、可符号化的候选代码地址，可能漏掉被覆盖的值，也可能把普通数据误认为返回地址。它不能替代完整的展开信息；准确的调用关系仍需结合异常帧、函数帧和反汇编判断。

RAM 区示例数据是固定的合成字节，不含真实秘密。移植到产品时应只选择排障必需的结构或少量全局状态，先清除密钥、令牌、个人数据和通信缓冲区，再考虑压缩、加密与传输鉴权。QEMU 结果用于验证软件格式和异常入口行为，不代表真实芯片的电气时序、Flash 写入寿命、掉电原子性或无线传输功耗。
