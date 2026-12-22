# GNU ld map 文件分析：Flash、RAM 与对象排行实验

**对应教程**：https://geek-doc.cn/firmware/beginner/firmware-map-flash-ram-peak.html

这个实验用一个可运行的 Cortex-M3 裸机程序生成真实链接 map，把输出节、输入节、目标文件和归档成员对应起来，并按对象统计 Flash 与 RAM。工程包含代码、字符串、只读查表、已初始化变量、零初始化缓冲区和静态库，可比较普通优化、`-O0` 以及加入大数组后的三版结果。

## 环境

验证时使用：

- macOS x86_64
- `arm-none-eabi-gcc` 16.2.0
- GNU Binutils 2.47.20260726
- QEMU 11.1.2（`qemu-system-arm`）
- Python 3.15.2，仅使用标准库

交叉编译参数为 Cortex-M3/Thumb、`-ffunction-sections`、`-fdata-sections`、`--gc-sections` 和 `-nostdlib`。工程自带定宽整数类型，不依赖 newlib 或其他 C 库。

## 复现

```bash
./build.sh
./run.sh
```

`build.sh` 会重新生成 `build/` 与 `results/`，构建以下三个版本：

| 版本 | 编译选项 | 额外内容 |
|---|---|---|
| `size` | `-Os` | 基线 |
| `o0` | `-O0` | 相同功能，关闭优化 |
| `fat` | `-Os` | 4096 B 的 `extra_lut` 与 2048 B 的 `diag_snapshot` |

只想重新分析已有 map 时，不必重新编译：

```bash
python3 analyze_map.py results/size.map \
  --size-file results/size.size.txt --top 12

python3 analyze_map.py results/size.map \
  --diff results/fat.map --top 10

python3 analyze_map.py results/fat.map \
  --group symbol --top 20

python3 analyze_map.py --selftest
```

`--group` 支持 `object`、`archive`、`section` 和 `symbol`。`--json-out` 可输出结构化结果；传入另一版 map 作为 `--diff` 可查看总占用和对象增量。

## 实测结果

`arm-none-eabi-size` 的三版数据如下，单位均为字节：

| 版本 | text | data | bss | Flash：text + data | RAM：data + bss |
|---|---:|---:|---:|---:|---:|
| `size` | 2720 | 12 | 896 | 2732 | 908 |
| `o0` | 3196 | 12 | 900 | 3208 | 912 |
| `fat` | 6824 | 12 | 2944 | 6836 | 2956 |

这里的 Flash/RAM 口径只适用于本工程的链接脚本：`.data` 的初值占一份 Flash，其运行副本占一份 RAM；`.bss` 只占 RAM。分析器会把 map 汇总结果与 `size` 的 `text/data/bss` 对账，不一致时返回非零状态。

基线中较大的对象包括：

| 对象 | Flash / B | RAM / B |
|---|---:|---:|
| `libsupport.a(font.o)` | 1564 | 0 |
| `main.o` | 464 | 0 |
| `metrics.o` | 218 | 132 |
| `protocol.o` | 117 | 257 |
| `diagnostics.o` | 54 | 516 |

从 `size` 切到 `fat` 后，总 Flash 增加 4104 B，总 RAM 增加 2048 B。其中 `metrics.o` 增加 4098 B Flash，`diagnostics.o` 增加 2048 B RAM；其余变化来自少量代码和对齐填充。符号榜可直接看到 `extra_lut` 为 4096 B、`diag_snapshot` 为 2048 B。

## QEMU 运行

`run.sh` 使用 `lm3s6965evb` 机器、UART0 和 semihosting。三个 ELF 都会打印 `.data` 初值、`.bss` 清零结果、`_ebss`、栈顶和 `DONE`，随后正常退出。原始输出保存在 `results/qemu-*.log`。

该机器的链接区域设置为 256 KiB Flash 和 64 KiB RAM。若换到真实 STM32 或其他 MCU，必须按具体型号的数据手册修改 `linker.ld` 中的 `FLASH`、`RAM` 起始地址与长度，以及 UART 寄存器地址。QEMU 输出用于验证启动、数据复制和清零逻辑，不代表真实芯片的时序、功耗或电气行为。

map 反映链接期的静态分配，不包含运行时调用栈、中断嵌套、递归、动态分配或 RTOS 任务栈的实际高水位。`_ebss` 到 `_estack` 的地址差也不是已经使用的栈空间。

## 目录

- `src/`：启动代码、串口、指标、协议与诊断模块
- `support/`：会被归档的校验和与字库代码
- `linker.ld`：Flash/RAM、`.data` 装载地址和 `.bss` 布局
- `analyze_map.py`：map 解析、聚合、版本差异和自测
- `results/`：三版原始 map、`size`、`nm`、节头、分析结果、差异与 QEMU 输出
- `build.sh`、`run.sh`：构建和运行入口
