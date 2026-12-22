# Cortex-M 向量表与复位入口核对实验

**对应教程**：[向量表与复位入口：从上电取指到 data/bss 初始化的逐项核对](https://geek-doc.cn/firmware/beginner/firmware-vector-table-reset-entry.html)

这个实验构造一个最小 Cortex-M3 固件，并保留六组构建：正确启动、错误初始 SP、偶数复位入口、指向错误的中断处理函数、跳过 `.data` 拷贝、跳过 `.bss` 清零。每组都保存向量原始字、符号表、反汇编、链接 map、节头、串口输出和 QEMU 状态，用来对照“链接器认为应该是什么”与“CPU 实际取到了什么”。

## 环境

- macOS 26.5.2，Darwin 25.5.0，x86_64
- `arm-none-eabi-gcc` 16.2.0
- GNU Binutils 2.47.20260726
- QEMU 11.1.2，机器 `lm3s6965evb`，Cortex-M3
- Python 3.15.2，分析脚本只使用标准库

QEMU 的 Flash 为 256 KiB、RAM 为 64 KiB，UART0 用作唯一串口输出。实验不依赖开发板、RTOS 或厂商启动库。

## 复现

安装交叉编译工具链、QEMU 和 Python 3，并确保 `arm-none-eabi-gcc`、`arm-none-eabi-objdump`、`qemu-system-arm` 在 `PATH` 中，然后执行：

```bash
./run.sh
```

脚本会依次构建并运行六组固件，把完整终端记录写入 `results/run1.log`。每组运行都有 3 秒超时；检测到 `RUN_DONE`、`HARDFAULT` 或 `DEFAULT_HANDLER` 后结束当前 QEMU。最后自动解析结果，核对链接布局与各组故障现象。

只根据已经保存的结果重新生成汇总：

```bash
python3 analyze.py
```

也可以单独构建某一组：

```bash
make VARIANT=correct DEFINES='-DPREFILL_RAM' all disasm
qemu-system-arm -M lm3s6965evb -nographic -monitor none -no-reboot \
  -kernel build/correct/firmware.elf
```

## 故障注入方式

所有变体都先把 `_sdata` 到 `_ebss` 的 RAM 范围填成 `0xBAD0BAD0`。这样即使 QEMU 初始 RAM 恰好为零，漏掉拷贝或清零也会留下可观察的错误值。该图案只是实验探针，不表示真实芯片上电后的 RAM 内容。

| 变体 | 编译宏 | 改变的内容 |
|---|---|---|
| `correct` | `PREFILL_RAM` | 保留正确 SP、Reset_Handler、`.data` 拷贝和 `.bss` 清零 |
| `bad-sp` | `PREFILL_RAM BAD_SP` | 向量第 0 项改为 `0x20000000`，即 RAM 最低地址 |
| `reset-even` | `PREFILL_RAM BAD_RESET_EVEN` | 向量第 1 项改为精确的偶数地址 `0x00000040`，不保留 Thumb bit |
| `reset-wrong` | `PREFILL_RAM BAD_RESET_WRONG` | 向量第 1 项改为 `Default_Handler` |
| `no-data` | `PREFILL_RAM SKIP_DATA_COPY` | 跳过 `.data` 从 Flash LMA 到 RAM VMA 的拷贝 |
| `no-bss` | `PREFILL_RAM SKIP_BSS_CLEAR` | 跳过 `.bss` 清零 |

## 本次实测

正确镜像中，`_estack` 和向量第 0 项均为 `0x20010000`；`Reset_Handler` 符号为 `0x00000040`，向量第 1 项为 `0x00000041`。`.data` 的 VMA 范围是 `0x20000000–0x2000000c`，LMA 是 `0x000005f0`；`.bss` 范围是 `0x2000000c–0x2000001c`。修改代码或编译选项后这些地址可能变化，应以当次 map、符号表和串口输出为准。

| 变体 | 向量 SP | 向量复位项 | 最终输出或状态 | `.data` 异常字 | `.bss` 异常字 |
|---|---:|---:|---|---:|---:|
| `correct` | `0x20010000` | `0x00000041` | `RUN_DONE`，初始化检查通过 | 0 | 0 |
| `bad-sp` | `0x20000000` | `0x00000041` | `HARDFAULT`，未到 `main` | 未执行到检查 | 未执行到检查 |
| `reset-even` | `0x20010000` | `0x00000040` | `HARDFAULT`，未进入 Reset_Handler | 未执行到检查 | 未执行到检查 |
| `reset-wrong` | `0x20010000` | `0x000000c1` | `DEFAULT_HANDLER`，未到 `main` | 未执行到检查 | 未执行到检查 |
| `no-data` | `0x20010000` | `0x00000041` | 到达 `main`，`INIT_RESULT=FAIL` | 3 | 0 |
| `no-bss` | `0x20010000` | `0x00000041` | 到达 `main`，`INIT_RESULT=FAIL` | 0 | 4 |

`bad-sp` 的复位汇编本身不依赖压栈，仍可能执行数据搬运；进入 `main` 后的函数序言首次压栈时暴露问题。QEMU 异常跟踪记录了 `BFSR.STKERR`。`reset-even` 的跟踪记录 `INVSTATE UsageFault`，随后进入 HardFault。不同 QEMU 版本或真实芯片上的异常优先级、故障状态位和具体链路可能不同，不能把这一条路径当成所有 Cortex-M3 设备的唯一行为。

## 目录

- `src/startup.S`：向量表、RAM 预填、`.data` 拷贝、`.bss` 清零和异常输出。
- `src/linker.ld`：Flash/RAM 布局、VMA/LMA 符号和栈顶。
- `src/main.c`：打印向量、链接符号、MSP、VTOR 和全局变量检查结果。
- `run.sh`：完整构建、运行和汇总入口。
- `run_qemu.py`：串口读取、标记检测、超时和 QEMU 跟踪。
- `analyze.py`：解析结果并核对关键布局与故障现象。
- `results/`：每组 ELF 的文本证据、QEMU 日志、状态和汇总。

`results/summary.json` 与 `results/summary.csv` 中的 `elapsed_ms` 只是本次主机侧等待观测时间，不是固件启动耗时，也不能用于比较启动性能。

## 结果边界

- 实验镜像把向量表链接到地址 `0x00000000`，并只读取 `SCB->VTOR`，当前值为 `0`；没有执行 VTOR 重定位。
- QEMU 不模拟真实芯片的 Flash 等待周期、上电时序、时钟、电气噪声和全部异常优先级实现。
- 这里使用 LM3S6965 的地址与 UART0；换到其他 MCU 时，应按其数据手册修改内存地址、栈大小、串口和异常处理。
- 真实工程还要检查中断向量数量、向量表对齐、入口 Thumb 位、链接脚本是否保留向量节，以及芯片是否要求特定的启动头或偏移。
