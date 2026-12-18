# C++ likely / unlikely 分支提示与代码布局基准

**对应教程**：<https://geek-doc.cn/concepts/cpp-perf/cpp-likely-unlikely-attribute-layout.html>

同一套条件累加逻辑编译成四个二进制：无提示、`true` 分支 `[[likely]]`、`true` 分支 `[[unlikely]]`，以及只给 `else` 加 `[[unlikely]]`。输入为确定性随机数，阈值对应的目标 `true` 比例分别为 50%、90%、99%（有限样本的实际比例会有小幅波动），采集耗时、cycles、instructions、branches、branch-misses 和 `L1-icache-load-misses`。

## 复现环境

- Linux x86-64，支持硬件 PMU；`L1-icache-load-misses` 需在虚拟机中可用
- g++ 11.4.0、Python 3、perf 5.15.209、`taskset`、`objdump`、`readelf`
- 实测：Ubuntu 22.04.5、内核 5.15.0-190、KVM、Intel Xeon Platinum 8374C，2 vCPU
- 若 perf 报权限错误，可在一次性实验环境中执行 `sudo sysctl -w kernel.perf_event_paranoid=1`；不要随意修改生产主机的全局权限

## 运行

```bash
make
ROUNDS=7 N=8388608 bash run.sh
```

`N` 是每次正式遍历处理的输入数，`ROUNDS` 是每个“true 比例 × 构建”组合的独立进程轮数。每个进程先构造输入并预热，驱动附加 `perf stat -p` 后再开始正式遍历。测试进程尽量固定到 CPU 0，每轮轮换四种构建的执行顺序。

统一编译参数：

```text
-O2 -std=c++20 -Wall -Wextra
-fno-if-conversion -fno-if-conversion2
-fno-tree-vectorize -fno-tree-slp-vectorize
```

这些开关用于保持受控标量代码，避免 if-conversion 和自动向量化改变比较对象。冷路径包含 24 步直连的整数运算，让布局变化有足够的代码体积；它不是生产代码模板。运行后请查看 `results/disassembly-<mode>.txt`，核对实际基本块和跳转，而不是只根据源码中的属性推断布局。

## 实测结果

每格 7 轮，下表为中位数；完整范围、四分位距、逐轮样本、原始 perf CSV 和反汇编在 `results/`。

| true 比例 | 构建 | 耗时中位 (ms) | L1 I-cache miss 中位 | branch-misses 中位 |
|---:|---|---:|---:|---:|
| 50% | none | 162.220 | 41,746 | 4,196,934 |
| 50% | true-likely | 165.234 | 44,300 | 4,197,621 |
| 50% | true-unlikely | 165.191 | 39,278 | 4,199,325 |
| 50% | false-unlikely | 165.145 | 44,440 | 4,197,303 |
| 90% | none | 38.367 | 20,174 | 854,203 |
| 90% | true-likely | 39.590 | 21,036 | 866,361 |
| 90% | true-unlikely | 39.159 | 20,619 | 847,235 |
| 90% | false-unlikely | 39.562 | 20,065 | 865,509 |
| 99% | none | 11.526 | 18,039 | 87,925 |
| 99% | true-likely | 11.646 | 16,555 | 87,917 |
| 99% | true-unlikely | 14.594 | 16,437 | 87,470 |
| 99% | false-unlikely | 11.618 | 16,502 | 87,934 |

在这个工作负载上，没有观察到稳定的 I-cache miss 或耗时改善。99% true 时，反转提示的 `true-unlikely` 把热路径放到较远的位置，每轮多执行约 820 万条指令和 820 万条 branches，耗时中位增加约 26.6%。`true-likely` 与 `false-unlikely` 的 `run_pass` 反汇编相同：把热分支标成 likely，或把冷分支标成 unlikely，在这个 GCC 版本中得到了相同布局。

`branches` 包含循环回边和布局产生的额外无条件跳转，因此不同构建的 branches 总数可能不同，`branch-misses / branches` 的分母也不同。所有构建在同一 true 比例下 checksum 一致。结论只适用于上述 CPU、编译器和循环形态，不表示 `[[likely]]` 永远无效；大型函数、前端瓶颈和不同编译器仍需单独测量。
