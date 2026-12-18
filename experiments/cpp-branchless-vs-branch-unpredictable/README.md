# C++ 分支与无分支条件选择基准

**对应教程**：<https://geek-doc.cn/concepts/cpp-perf/cpp-branchless-vs-branch-unpredictable.html>

对同一个有符号累加计算比较两种实现：输入小于 128 时加上输入，否则减去输入。`if` 版本保留显式数据分支；`branchless` 版本用 `seta`、`neg`、`xor` 和加法生成同样的结果。输入覆盖均匀随机、单调有序和全 true 三种分布，并采集 `branches`、`branch-misses`、`cycles`、`instructions`。

## 复现环境

- Linux x86-64，支持硬件 PMU 的虚拟机或物理机
- g++ 11.4.0、Python 3、`perf`、`taskset`、`objdump`
- 实测：Ubuntu 22.04.5、内核 5.15.0-190、KVM、Intel Xeon Platinum 8374C，2 vCPU
- 若 `perf stat` 报权限错误，可在一次性实验环境中临时执行 `sudo sysctl -w kernel.perf_event_paranoid=1`；不要为了测量随意修改生产主机的全局权限

## 运行

```bash
make
ROUNDS=7 N=67108864 bash run.sh
```

`N` 是每次测量处理的输入数，`ROUNDS` 是每个“输入分布 × 实现”组合的独立进程轮数。脚本会先构造数据并预热一次，等驱动程序附加 `perf stat -p` 后才开始正式计时和计数，因此输入生成、排序或填充、预热与结果打印不进入主要测量区间。测试进程尽量固定到 CPU 0。

统一编译参数：

```text
-O2 -std=c++17 -Wall -Wextra
-fno-if-conversion -fno-if-conversion2
-fno-tree-vectorize -fno-tree-slp-vectorize
```

这些开关用于确保 `if` 版本仍然是标量条件分支，而不是被编译器转换成条件传送或向量掩码。它们是隔离分支预测成本的受控实验配置，不代表所有项目的最佳生产编译选项。运行后请查看 `results/disassembly.txt`，确认两个热循环的实际指令形态。

## 实测结果

每格 7 轮，下表为耗时中位数；完整最小值、最大值、四分位距、逐轮样本和原始 perf CSV 在 `results/`。

| 输入分布 | 实现 | 耗时中位 (ms) | branch-misses 中位 | 全部分支未命中率中位 |
|---|---|---:|---:|---:|
| random | if | 287.795 | 33,577,560 | 22.7628% |
| random | branchless | 71.019 | 23,064 | 0.0287% |
| sorted | if | 34.107 | 22,841 | 0.0155% |
| all-true | if | 33.263 | 22,759 | 0.0154% |
| sorted | branchless | 71.156 | 23,336 | 0.0290% |
| all-true | branchless | 71.008 | 22,785 | 0.0284% |

随机输入下，分支版约每处理一个元素产生 0.50 次分支预测失败；无分支版约快 4.05 倍。有序和全 true 输入下，分支预测器几乎总能猜中，分支版反而比无分支版快约 2.1 倍。三种输入下，两版每轮 checksum 都一致。

`branches` 包含循环控制分支，所以表中的“全部分支未命中率”不是单个数据分支的方向预测错误率。不同 CPU、编译器、输入规模和自动向量化策略会改变绝对数值；本实验只比较上述标量实现，不构成“无分支永远更快”的结论。
