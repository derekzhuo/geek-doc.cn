# DS-007：摊还复杂度实测

**对应教程**：https://geek-doc.cn/data-structures/intermediate/ds-amortized-analysis-measured.html（文章上线后可访问）

用一个从零实现的 `uint64_t` 动态数组观察尾部追加：初始容量为 8，容量不足时翻倍；扩容时显式执行 `malloc`、复制旧元素、释放旧数组。程序同时记录每次 push 的计时区间、容量、本次搬运元素数，以及整轮不插桩的总耗时。

## 快速复现

Linux 需要 C17 编译器、`make`、`bash` 和 Python 3（仅汇总与绘图需要）。

```bash
make clean
make all
make test
make sanitize
```

完整测量：

```bash
mkdir -p results
bash scripts/run-all.sh 2>&1 | tee results/benchmark.log
bash scripts/overview.sh results/benchmark.log > results/overview.log
```

在装有 Docker 的机器上，可使用本次同一镜像：

```bash
docker run --rm -v "$PWD:/work" -w /work geek-eda:ccache \
  bash scripts/run-all.sh 2>&1 | tee results/benchmark.log
```

汇总、校验并绘图：

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/python scripts/analyze.py results/raw \
  --results-dir results \
  --plot results/ds-amortized-analysis-measured.svg
```

也可以单独运行一个规模：

```bash
./build/amortized_bench --n 64000 --rounds 7 \
  --rounds-csv results/raw/batch-64000.csv
```

逐次记录时间线：

```bash
./build/amortized_bench --n 50000 --rounds 7 \
  --rounds-csv results/raw/timeline-rounds.csv \
  --timeline-csv results/timeline.csv \
  --expansions-csv results/expansions.csv
```

## 测量口径

- 每轮都重新创建数组，初始容量 8 的分配不计入；正式 push 包含扩容。
- 元素是预先计算的确定性 `uint64_t`，每轮结束逐值核对并比较 XOR 校验和，避免写入被优化或操作序列走错。
- 核心数组实现与计时程序分别编译，不使用 LTO；正式构建为 `-O2 -std=c17 -Wall -Wextra -Werror -Wpedantic`。
- 每个规模先完整预热一次，再测 7 轮，保留最小值、中位数和最大值，不删除离群轮次。
- `batch` 只在整轮循环前后读取 `CLOCK_MONOTONIC`，用于计算整轮平均。
- `timeline` 在每次 push 前后读取时钟，用于定位扩容。该区间包含时钟读取、函数调用、循环和分支成本，不等于纯 `memcpy` 或纯 `push` 成本。
- 空计时区间每轮累计 200,000 次“连续读取两次时钟、中间不执行 push”的样本并求平均，再取 7 轮平均值的中位数；它只作为时钟读取开销的参考，不从 push 区间中逐项扣除。
- 搬运次数由扩容代码精确累加；它不依赖墙钟，也不声称是 CPU 实际执行的缓存行或物理页复制次数。

## 本次结果

2026-12-19 的 7 轮中位数如下。完整逐轮值见 `results/raw/`。

| mode | n | 中位 ns/push | 总搬运元素 | 搬运/push | 扩容次数 | 最终容量 |
|---|---:|---:|---:|---:|---:|---:|
| batch | 1,000 | 3.750 | 1,016 | 1.016000 | 7 | 1,024 |
| batch | 4,000 | 3.559 | 4,088 | 1.022000 | 9 | 4,096 |
| batch | 16,000 | 5.582 | 16,376 | 1.023500 | 11 | 16,384 |
| batch | 64,000 | 7.524 | 65,528 | 1.023875 | 13 | 65,536 |
| batch | 256,000 | 7.563 | 262,136 | 1.023969 | 15 | 262,144 |
| batch | 1,000,000 | 6.825 | 1,048,568 | 1.048568 | 17 | 1,048,576 |
| timeline | 50,000 | 34.964 | 65,528 | 1.310560 | 13 | 65,536 |

时间线中，第 32,769 次 push 从容量 32,768 扩到 65,536，显式复制 32,768 个元素；该次测量区间的 7 轮中位数为 86,887 ns，最小到最大为 78,935–111,687 ns。同一位置扩容后的累计搬运平均为 1.999694834 个/次，到第 50,000 次时降为 1.310560000 个/次。

因此，累计搬运平均不是单调收敛到 1，而是在每个扩容尖峰后接近 2，再随普通追加下降；在容量 `C` 固定的一个增长周期内，它位于约 1 到 2 之间。这正是“总工作量为 O(n)，摊还每次 O(1)”与“单次扩容最坏 O(n)”的区别。

## 环境与限制

- Docker Desktop 中的 Ubuntu 24.04，x86_64，内核 `6.5.11-linuxkit`。
- CPU 报告为 Intel Core i7-9750H @ 2.60 GHz，容器可见 12 个 CPU；cgroup `cpu.max=max 100000`、`memory.max=max`。
- GCC 13.3.0，GNU Make 4.3；绘图使用 Python 3.13.7 与 matplotlib 3.11.2。
- 运行前 1、5、15 分钟负载均为 1.00；未绑核、未独占宿主机，也未采集 PMU、cache-miss 或频率数据。
- 容器没有 `perf` 可执行文件，不能把扩容时间进一步拆成分配器、页错误、复制和缓存贡献。
- 只测量 8 字节普通数据、显式复制和翻倍策略，不代表 `realloc` 原地扩展、C++ 对象移动、其他增长因子或多线程场景。
- 有限规模墙钟曲线不能单独证明渐近复杂度；O(1) 摊还结论还需要总搬运次数的代数求和。

## 文件

- `src/dynamic_array.c`、`src/dynamic_array.h`：手写数组、扩容与精确计数。
- `src/bench.c`：计时、校验和、逐轮 CSV、逐位置中位数与扩容明细。
- `src/test_dynamic_array.c`：边界、扩容、值保持和搬运总数测试。
- `scripts/run-all.sh`：环境记录、严格编译、功能与 sanitizer 检查、完整测量。
- `scripts/analyze.py`：检查各轮一致性、汇总 CSV/Markdown、生成 SVG。
- `scripts/overview.sh`：提取终端展示所需的真实运行记录。
- `results/raw/`：计时器、预热、6 个规模的 7 轮记录和时间线轮次记录。
- `results/timeline.csv`：50,000 个操作位置的 7 轮中位数、范围、累计时间和累计搬运。
- `results/expansions.csv`、`results/expansion-summary.csv`：逐轮及汇总的扩容事件。
- `results/summary.csv`、`results/summary.md`：规模汇总。
- `results/benchmark.log`、`results/overview.log`：完整与摘录日志。
- `results/ds-amortized-analysis-measured.svg`：由 `timeline.csv` 直接生成的实测图。
- `results/checksums.sha256`：原始数据与时间线文件的 SHA-256。
