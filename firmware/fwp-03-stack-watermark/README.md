# Cortex-M 栈水位与越界守卫实验

**对应教程**：[栈水位与栈溢出：哨兵填充、测量盲区和越界破坏](https://geek-doc.cn/firmware/intermediate/firmware-stack-watermark-overflow.html)

这个实验用一个最小 Cortex-M3 裸机固件观察三件事：哨兵填充怎样估算栈水位、栈区满了以后扫描结果会怎样、越界写是否一定会立刻触发 HardFault。QEMU 的 `lm3s6965evb` 模型负责运行固件，串口输出全部地址、水位和守卫数组状态。

## 环境

- macOS 26.5.2，Darwin 25.5.0，x86_64
- `arm-none-eabi-gcc` 16.2.0
- GNU Binutils 2.47.20260726
- QEMU 11.1.2，机器 `lm3s6965evb`
- Python 3.15.2，仅使用标准库

实验不依赖开发板、真实外设或 RTOS。QEMU 结果用于理解指令、内存布局和软件行为，不代表真实芯片的电气特性、中断时序或 MPU 配置。

## 内存布局

链接脚本把 4096 字节栈放在 SRAM 中，并让 16 个字的 `below_stack` 守卫数组紧邻栈的低地址边界。守卫初值为 `0xDEADBEEF`，探针向栈帧写入 `0x5A5A5A5A`，栈填充值为 `0xA5A5A5A5`。

本次构建的地址为：

- `.bss`：`0x20000000–0x20000007`
- 守卫数组：`0x20000008–0x20000047`
- 栈区：`0x20000048–0x20001047`，闭区间，共 4096 字节

修改源码、编译选项或链接脚本后，地址可能变化；以串口和 `results/*-symbols.txt` 的当次结果为准。

## 复现

安装 `arm-none-eabi-gcc`、`arm-none-eabi-binutils`、QEMU 和 Python 3，并确保它们在 `PATH` 中，然后执行：

```bash
./run.sh 2>&1 | tee results/run1.log
```

脚本依次构建并运行三组固件，保存 `.su`、链接映射、符号表、反汇编和串口日志，最后调用分析程序。单独根据已有结果生成汇总：

```bash
python3 analyze.py
```

三组的探针局部数组分别为 256、968、1020 个字，也可以通过 `NORMAL_WORDS`、`NEAR_WORDS`、`OVERFLOW_WORDS` 环境变量覆盖。

## 本次实测

`.su` 合计取 `main` 与 `probe_work` 两个同时存在的调用链帧；`PEAK_SPAN` 是 `_stack_end - probe_work 内记录的 SP`；`used_inside` 是哨兵扫描在 4096 字节栈区内找到的已用字节。

| 模式 | `probe_work` 帧 | `main` 帧 | `.su` 合计 | SP 峰值跨度 | 哨兵栈内已用 | 剩余哨兵空间 | 守卫改写 | HardFault |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| normal | 1040 B | 32 B | 1072 B | 1072 B | 1072 B | 3024 B | 0 字 | 无 |
| near | 3888 B | 32 B | 3920 B | 3920 B | 3920 B | 176 B | 0 字 | 无 |
| overflow | 4096 B | 32 B | 4128 B | 4128 B | 4096 B | 0 B | 8 字 | 无 |

越界组的 SP 比 `_stack_start` 低 32 字节，`below_stack[15]` 到 `below_stack[8]` 共 8 个字从 `0xDEADBEEF` 变成 `0x5A5A5A5A`。地址最高的 `below_stack[15]` 位于 `0x20000044`，是本次越界沿地址下降方向碰到的第一个守卫字。`probe_work` 返回后第一次 `GUARD_CHECK poll=1` 就报告了变化；没有异常自动上报，也没有 HardFault。

## 结果边界

- 哨兵只能报告栈区内最低被改写的位置；越界后它最多显示 4096 B 已用，不能给出实际越界距离。
- 本次是 `-O0`、无中断抢占、无 RTOS 的最小裸机路径，所以 `.su` 调用链合计与 SP 峰值跨度一致。这不是所有固件都成立的公式。
- 真实系统还要考虑中断和异常压栈、MSP/PSP 切换、任务各自独立的栈、优化与内联、动态栈分配以及调用图不完整等因素。
- 守卫数组是有意放在栈旁的观测对象。实际产品中，紧邻栈的可能是其他 `.bss` 变量、堆、另一任务栈或未映射地址，后果取决于链接布局和内存保护配置。
