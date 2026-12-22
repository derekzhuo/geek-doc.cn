# fwp-02：HardFault 异常栈帧现场还原

**对应教程**：https://geek-doc.cn/firmware/intermediate/firmware-hardfault-stack-frame-pc-lr.html

这个最小 Cortex-M3 工程在 QEMU `lm3s6965evb` 上注入两类真实异常，并在异常入口读取硬件压入的 8 个字：

- `udf-forced`：执行未定义指令 `0xde00`，关闭 UsageFault 独立处理，异常升级为 HardFault；MSP，`HFSR.FORCED=1`。
- `usage-psp`：同样执行未定义指令，打开 UsageFault；线程模式切换到 PSP，验证 `EXC_RETURN=0xFFFFFFFD` 时从 PSP 取帧。
- `mpu-handler`：把 `0x20008000` 所在 4 KiB SRAM 区域配置为不可访问，打开 MemManage；读取该地址触发 `DACCVIOL`，`MMFAR` 保存故障地址。

程序通过 PL011 UART0 输出寄存器，运行到 `FWP_DONE` 后停在循环里；`run.sh` 检测到标记后结束 QEMU，并调用 `addr2line` 与 `objdump` 映射栈中的 PC 和 LR。

## 环境

本次记录使用：

- macOS 26.5.2（Darwin 25.5.0），QEMU 使用 TCG；
- `arm-none-eabi-gcc` 16.2.0；
- GNU objdump / addr2line 2.47.20260726；
- QEMU 11.1.2；
- Python 3.15.2（仅用于运行 QEMU 和解析日志）。

不需要开发板，也不依赖 semihosting。

## 复现

```bash
./run.sh
```

如果交叉工具链不在 `PATH`，可通过 `CROSS` 指定前缀后执行 `make`；`run.sh` 会自动把 `/usr/local/bin` 加入 `PATH`（存在时）。QEMU 不在 `PATH` 时设置 `QEMU_BIN=/path/to/qemu-system-arm`。

单独运行一个场景：

```bash
make build/usage-psp.elf
python3 scripts/qemu_run.py --qemu qemu-system-arm --machine lm3s6965evb \
  --timeout 8 build/usage-psp.elf
```

生成完整反汇编：

```bash
make disasm
```

产物：

- `results/run1.log`：三个场景的完整串口输出、版本信息和 PC/LR 符号化结果；
- `results/disasm-<variant>.txt`：带源码混排的反汇编；
- `build/`：ELF、map 和单次 QEMU 日志，不入库。

## 阅读结果时注意

- `EXC_RETURN` 是 handler 入口 LR 中的特殊返回值；栈帧里的 `FRAME_LR` 是被中断代码的返回地址，两者不是同一个寄存器。
- `FRAME_XPSR=0x01000200` 中的 bit9 表示异常入口进行了 4 字节栈对齐填充；本次 PSP 场景的 `FRAME_PTR` 为 `0x200003D8`，PSP 初始栈顶为 `0x20000400`。
- PC、LR 和函数地址会随编译器版本、优化级别和源码变化；以同一次构建的 ELF/map 为准。
- 本次两组故障都没有有效 BFAR，因此日志中的 `SCB_BFAR=0`；不要在 `BFARVALID` 未置位时把它解释成故障地址。
- 在本机 QEMU 上直接读取未映射的 `0xDEADBEEF` 没有产生总线异常，因此没有把它作为 `PRECISERR` 的证据。真实芯片上的非法访问是否报错、返回值是什么，取决于总线、存储器和外设实现；精确/非精确 BusFault 需要在具体硬件上复测。
- QEMU 结果用于理解异常入口、寄存器和故障状态位，不代表真实 MCU 的电气时序、Flash 行为或外设错误响应。
