# DS-001：大 O 复杂度测量框架

**对应教程**：https://geek-doc.cn/data-structures/beginner/ds-big-o-measurement-framework.html

用同一套 C17 计时与统计流程观察四种工作负载：数组随机访问、有序数组二分查找、线性扫描和嵌套无序对工作。程序保留每个 `n` 的逐轮耗时、重复次数、工作量与校验和，不只输出一个平均值。

## 目录

- `src/main.c`：参数解析、规模扫档、迭代校准、预热、计时、中位数与 CSV 输出。
- `src/workloads.c`：固定输入、确定性查询和四种工作负载。
- `src/test_workloads.c`：二分边界、确定性、线性扫描预期校验和等自检。
- `scripts/run-all.sh`：记录环境、编译、自检并运行完整矩阵。
- `scripts/analyze.py`：汇总最小值、中位数、最大值，做最小二乘拟合并绘图。
- `scripts/overview.sh`：从完整日志提取环境和代表性规模。
- `results/measurements.csv`：255 条逐轮记录，51 个规模点，每点 5 轮。
- `results/summary.csv`：每个规模点的轮次、最小值、中位数、最大值和重复次数。
- `results/fits.csv`：全范围与后半段范围的拟合结果。
- `results/benchmark.log`：完整编译、自检、环境和逐点汇总。
- `results/overview.log`：终端展示用摘录。
- `results/growth.svg`：由本次 CSV 直接生成的四面板曲线。

## 编译与自检

Linux 上需要支持 C17 的 C 编译器、`make` 和 `bash`：

```bash
make clean
make
make test
```

默认编译选项为：

```bash
-O2 -std=c17 -Wall -Wextra -Werror -Wpedantic
```

完整运行：

```bash
mkdir -p results
./build/big_o_bench --rounds 5 --target-ms 20 --output results/measurements.csv
```

也可以一次执行环境记录、编译、自检和基准：

```bash
bash scripts/run-all.sh 2>&1 | tee results/benchmark.log
```

在装有 Docker 的机器上，可在本目录使用同一 Linux 环境：

```bash
docker run --rm -v "$PWD:/work" -w /work geek-eda:ccache \
  bash scripts/run-all.sh 2>&1 | tee results/benchmark.log
```

若 `results/benchmark.log` 已由 `run-all.sh` 重新生成，再执行：

```bash
make overview
```

## 拟合与绘图

Python 侧只依赖 matplotlib；建议使用虚拟环境：

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
make analyze PYTHON=.venv/bin/python
```

也可以直接运行：

```bash
.venv/bin/python scripts/analyze.py results/measurements.csv \
  --results-dir results --plot results/growth.svg
```

脚本对四类负载使用不同的横轴变换：

| 工作负载 | 报告单位 | 拟合自变量 |
|---|---|---|
| `constant` | ns/access | 常数均值基线 |
| `binary` | ns/search | `log2(n)` |
| `linear` | ns/scan | `n` |
| `quadratic` | ns/pass | `n(n-1)/2` |

每点先由短时校准估算重复次数，使一轮达到约 20 ms，再以相同重复次数预热一次并测量 5 轮。`constant` 与 `binary` 的 `n` 从 1,024 到 8,388,608，按 2 的幂递增；`linear` 使用相同规模；`quadratic` 使用 128、256、512、768、1024、1536、2048、3072、4096。

CSV 中 `timed_operations` 是耗时的归一化分母。线性扫描的一次 operation 是一整趟 `n` 元素扫描，平方工作的一次 operation 是一整趟 `n(n-1)/2` 个无序对，因此它们的 `work_per_operation` 分别记录 `n` 和无序对数量。不要把 `ns/scan`、`ns/pass` 与 `ns/element`、`ns/pair` 混用。

## 本次实测环境

- 2026-12-15T19:27:42Z 开始；Ubuntu 24.04.5 LTS，Linux 6.5.11-linuxkit x86_64。
- GCC 13.3.0，GNU Make；容器可见 12 个 CPU，`cpu.max=max 100000`、`memory.max=max`。
- 运行前负载均值为 1.77、1.59、1.35；共享 Docker Desktop 环境，未独占 CPU，也未做核绑定。
- `clock_getres(CLOCK_MONOTONIC)` 报告 1 ns。该值不代表每次读取没有开销，也不保证所有平台都有同样的实际分辨率。

代表性中位数如下，完整最小值、最大值与逐轮数据见 CSV：

| case | n | 中位数 | 最小值 |
|---|---:|---:|---:|
| constant | 1,024 | 1.621 ns/access | 1.613 ns/access |
| constant | 8,388,608 | 9.396 ns/access | 9.332 ns/access |
| binary | 1,024 | 50.980 ns/search | 49.957 ns/search |
| binary | 8,388,608 | 447.879 ns/search | 446.999 ns/search |
| linear | 1,024 | 529.637 ns/scan | 524.701 ns/scan |
| linear | 8,388,608 | 4.850 ms/scan | 4.791 ms/scan |
| quadratic | 128 | 4.685 us/pass | 4.650 us/pass |
| quadratic | 4,096 | 4.316 ms/pass | 4.288 ms/pass |

这些数字只属于上述环境与实现。数组访问包含确定性地址生成、一次加载和累加；二分查询使用固定的 65,536 个伪随机键并按固定顺序重复；线性扫描可被编译器向量化；平方循环的内层也可能获得优化。它们不是对应算法的唯一常数，更不是跨机器基准排名。

最小二乘的 `R²` 只描述所选规模范围内的拟合程度，不能证明渐进复杂度。负截距是有限范围线性模型的外推结果，不表示负的启动时间。缓存容量、分支预测、编译器优化、输入分布、机器负载和扫档范围都可能改变斜率与截距。复现时应保留原始 CSV，并在自己的目标机器上重新测量。
