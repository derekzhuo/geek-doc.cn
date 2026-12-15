# DS-002：数组与链表遍历的缓存局部性对照

**对应教程**：https://geek-doc.cn/data-structures/beginner/ds-cache-locality-array-vs-linked.html

同一批 64 位逻辑元素，在同一台 x86_64 Linux 容器中比较四种遍历布局：

- `array`：连续的 `uint64_t` 数组，每元素 8 字节。
- `heap`：每个节点单独调用 `malloc`，按逻辑顺序创建并链接。
- `pool`：节点来自同一块连续数组，按逻辑顺序链接。
- `shuffled`：每个节点仍单独分配，但用固定随机种子打乱“逻辑下标—分配顺序”的对应关系，再按逻辑顺序链接。

实验只计遍历，不计构建、分配、初始化和释放。每个规模先预热并校准重复次数，再以相同重复次数测 5 轮；每轮校验和必须等于 `n(n+1)/2 × repetitions`，否则程序报错。

## 快速复现

Linux 需要支持 C17 的编译器、`make`、`bash` 和 Python 3（仅绘图需要）。

```bash
make clean
make all
make test
```

完整矩阵为 `n=10,000 / 100,000 / 1,000,000 / 10,000,000`，每种结构每点 5 轮：

```bash
mkdir -p results
bash scripts/run-all.sh 2>&1 | tee results/benchmark.log
```

在装有 Docker 的机器上，可使用本次同一镜像：

```bash
docker run --rm -v "$PWD:/work" -w /work geek-eda:ccache \
  bash scripts/run-all.sh 2>&1 | tee results/benchmark.log
```

汇总与绘图：

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/python scripts/analyze.py results/raw \
  --results-dir results --plot results/traversal.svg
bash scripts/overview.sh results/benchmark.log > results/overview.log
```

也可以单独运行一个点：

```bash
./build/cache_bench --mode pool --n 1000000 --rounds 5 \
  --seed 20261216 --output results/raw/pool-1000000.csv
```

`--mode` 可取 `array`、`heap`、`pool`、`shuffled`。`--output` 指向逐轮 CSV；每轮记录重复次数、实际计时、ns/元素、校验和、请求字节、`malloc_usable_size` 和当前 RSS。

## 本次结果

下表为 2026-12-16 本次运行的 5 轮中位数，单位是 ns/元素；倍数也由中位数计算。

| n | 数组 | 独立节点 | 节点池 | 乱序链接 | 独立/数组 | 节点池/数组 | 乱序/数组 |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 10,000 | 0.336 | 1.642 | 1.218 | 6.905 | 4.88× | 3.62× | 20.5× |
| 100,000 | 0.348 | 1.729 | 1.143 | 12.957 | 4.97× | 3.29× | 37.3× |
| 1,000,000 | 0.445 | 3.523 | 1.566 | 78.291 | 7.91× | 3.52× | 175.8× |
| 10,000,000 | 0.582 | 2.964 | 1.754 | 108.897 | 5.10× | 3.02× | 187.3× |

最大规模的一整趟中位耗时分别为：数组 5.815 ms、独立节点链表 29.640 ms、节点池链表 17.538 ms、乱序链接链表 1,088.975 ms。

这些数字不是等字节对照：数组每元素只有值，链表节点在 x86_64 上为 16 字节（8 字节值加 8 字节 `next`），独立节点还涉及分配器元数据与对齐。最大规模的内存字段如下：

| 结构 | 请求字节 | `malloc_usable_size` 字节 | 首轮计时 RSS KiB |
|---|---:|---:|---:|
| 数组 | 80,000,000 | 80,003,056 | 79,768 |
| 独立节点 | 160,000,000 | 240,000,000 | 314,112 |
| 节点池 | 160,000,000 | 160,002,032 | 157,872 |
| 乱序链接独立节点 | 160,000,000 | 240,000,000 | 314,136 |

RSS 是进程当前常驻内存，包含运行时、库和分配器，不是纯数据字节，也不是峰值 RSS。`shuffled` 构建期使用的临时排列表和逻辑指针表在计时前已释放，因此不计入稳态结构内存，但会影响构建期峰值。

地址距离由程序在计时前遍历链接测得。最大规模下：

- 数组相邻元素距离恒为 8 字节。
- 本次 `heap` 的每条 `next` 都指向更高地址，相邻节点距离恒为 32 字节。
- `pool` 的链接距离恒为 16 字节。
- `shuffled` 约一半边指向更高地址、一半指向更低地址，平均绝对链接距离约 106,671,638 字节。

因此，`heap` 在本次运行中并不等同于“地址随机的链表”。它的顺序分配和递增链接是较快的重要布局前提；不能把这组 2.96 ns/元素外推成所有 malloc 链表的固定成本。

## 环境与测量边界

- Ubuntu 24.04.5 LTS，x86_64，内核 `6.5.11-linuxkit`。
- GCC 13.3.0，GNU Make 4.3；编译选项 `-O2 -std=c17 -Wall -Wextra -Werror -Wpedantic`。
- 容器可见 12 个 CPU，`cpu.max=max 100000`，`memory.max=max`；未绑核、未独占宿主 CPU。
- 运行前负载均值为 1.02、1.08、1.07；共享 Docker Desktop 环境中的其他活动未被排除。
- `clock_getres(CLOCK_MONOTONIC)` 报告 1 ns；这不代表每次计时读取没有开销。
- 镜像没有 `perf` 可执行文件，未取得硬件 cache-miss、TLB 或各级缓存命中计数。实验结论只依据墙钟时间、规模曲线、节点体积、可用内存和链接地址距离，不把时间差异直接证明为某一级缓存未命中。
- 同一批数据在预热和各轮中重复遍历，主要是热态、稳态测量，不是冷缓存单次访问延迟。数组简单循环可能被编译器向量化；链表还包含 `next` 加载和额外指令，因此时间差不是纯缓存贡献。
- 各规模重复次数不同，比较时使用 CSV 中的 `ns_per_element`，不要直接比较不同轮的原始 `elapsed_ns`。

## 文件

- `src/`：四种结构、链接布局统计、计时与边界自检。
- `scripts/run-all.sh`：环境记录、编译、自检和完整矩阵。
- `scripts/analyze.py`：逐轮校验、中位数、倍数、内存汇总和绘图。
- `scripts/overview.sh`：从完整日志提取终端展示用记录。
- `results/raw/`：16 个规模—结构组合的逐轮 CSV，共 80 条计时记录。
- `results/summary.csv`、`results/ratios.csv`：汇总与倍数。
- `results/summary.md`：自动生成的结果表。
- `results/benchmark.log`、`results/overview.log`：完整与摘录日志。
- `results/checksums.sha256`：原始 CSV 的 SHA-256。
- `results/traversal.svg`：由原始 CSV 直接生成的实测图。
