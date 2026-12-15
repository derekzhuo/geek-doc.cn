# mini-rv：从 smoke 测试开始搭建 RISC-V CPU

**对应教程**：https://geek-doc.cn/chip-design/kits/mini-rv-cpu.html

这个目录保存 mini-rv 系列逐步增量的可复现工程。当前只有验证工具链的 4 位加法 smoke 模块和测试平台，尚不包含寄存器堆、ALU、译码器、PC 或 CPU 顶层；后续部件随对应教程加入。

## 环境

- Icarus Verilog 13.0
- Verilator 5.054
- GNU Make

版本以 `results/environment.log` 的实测记录为准。不需要下载专有 EDA 工具。

## 运行

```bash
make clean
make test
make lint
```

`make test` 编译 `tests/` 下的测试平台并逐个运行，`make lint` 对 `src/` 中的设计文件执行 Verilator 检查，`make clean` 删除 `build/`。

smoke 测试覆盖 `3 + 5` 和 `15 + 15` 两组输入，全部通过时输出：

```text
smoke_tb: ALL TESTS PASSED
```

## 结果文件

- `results/environment.log`：系统架构、日期、工具版本和命令退出码。
- `results/make-test.log`：真实编译、运行过程与测试结果。
- `results/make-lint.log`：逐文件 lint 结果。

仓库只保存 RTL、测试、Makefile 和文本记录，不保存 `build/` 下的仿真产物。
