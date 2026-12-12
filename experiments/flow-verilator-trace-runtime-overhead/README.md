# Verilator 波形跟踪运行开销实验

**对应教程**：https://geek-doc.cn/eda/flow-verilator-trace-runtime-overhead.html（上线后生效）

这个实验用同一个六通道事务流核、同一份 C++ testbench 和固定 300,000 周期负载，只切换 Verilator 的波形跟踪形态：

- `notrace`：不实例化 trace 对象；
- `vcd`：启用 `--trace`，输出文本 VCD；
- `fst`：启用 `--trace-fst`，输出压缩 FST。

实验只回答回归调试中的运行成本问题：三档各跑 7 个独立进程，记录墙钟时间、最终波形字节数和功能签名。它不重复 FST/VCD 格式互转、峰值内存或 GTKWave 使用教程。

## 环境

- Ubuntu 24.04；
- Verilator 5.020；
- g++ 13.3；
- GNU Make 4.3；
- Python 3.12。

## 一键复现

```bash
make clean all
bash run.sh
```

也可以分步执行：

```bash
make all
python3 tools/bench.py
python3 tools/validate.py
```

三档二进制分别是 `sim-notrace`、`sim-vcd` 和 `sim-fst`。带波形的运行必须显式传入 `--trace waves/trace.vcd` 或 `--trace waves/trace.fst`。

## 结果文件

- `results/build.log`：三档干净构建日志；
- `results/env.log`：系统和工具版本；
- `results/bench.tsv`：21 次运行的逐轮数据；
- `results/bench-summary.txt`：每档中位数、最小最大值、最终文件体积和签名；
- `results/run-notrace.log`、`results/run-vcd.log`、`results/run-fst.log`：各档七轮原始输出；
- `results/validate.log`：校验结果。

`obj/`、`waves/` 和根目录二进制由 `.gitignore` 排除，仓库只保留源码、脚本和小体积文本结果。

## 使用边界

这些数字只代表当前六通道事务流核、300,000 周期、同一 testbench、同一信号层次和当前机器负载。改变信号数量、dump 层次、时钟边沿采样次数、存储介质或 Verilator 版本后，墙钟和文件体积都会变化；三档签名一致只能说明波形旁路没有改变本次仿真结果，不能替代功能覆盖率或设计验证签核。
