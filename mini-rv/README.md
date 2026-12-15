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

测试平台用统一的 `check_sum` 任务比较预期值与实际值；错误计数非零时调用 `$fatal(1, ...)`，使仿真和 `make test` 返回失败。`results/failure-injection.log` 记录了一次受控负例：只在临时副本中把 `3 + 5` 的预期值从 8 改为 9，实际输出 `expected 9 got 8`，`vvp` 返回 1，`make test` 返回 2。负例修改没有留在正式测试平台中。

## 结果文件

- `results/environment.log`：日期、系统架构、macOS 版本和工具版本，不包含各构建命令的退出码。
- `results/make-test.log`：`make clean`、编译、运行过程，以及 `make test` 的真实退出码。
- `results/make-lint.log`：逐文件 lint 结果和 `make lint` 的真实退出码。
- `results/failure-injection.log`：临时副本负例的 FAIL 输出，以及 `make test` 和直接运行 `vvp` 的非零退出码。

仓库只保存 RTL、测试、Makefile 和文本记录，不保存 `build/` 下的仿真产物。
