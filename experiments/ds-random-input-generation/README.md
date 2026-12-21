# ds-random-input-generation

**对应教程**：https://geek-doc.cn/data-structures/intermediate/ds-random-input-generation.html

每组一百万个 32 位键，共五类输入：均匀、已排序、逆序、高重复和偏态。实验用完全确定的 SplitMix64、拒绝采样和 Fisher–Yates 洗牌生成数据，保存每个文件的 SHA-256、实际分布统计、逐轮耗时和校验和。

## 快速复现

需要 C++17、GNU Make、Bash、Python 3。Python 标准库负责生成、校验和汇总；只有绘图需要 matplotlib。

```bash
make test
make sanitize
```

完整测量：

```bash
bash scripts/run-all.sh 2>&1 | tee results/run1.log
```

使用本次 Linux 容器环境：

```bash
docker run --rm --user "$(id -u):$(id -g)" \
  -v "$PWD:/work" -w /work geek-eda:ccache \
  bash scripts/run-all.sh 2>&1 | tee results/run1.log
```

默认参数为 `n=1000000`、键域 `[0,10000000)`、200,000 次查询、7 轮。可用环境变量 `N`、`KEY_RANGE`、`QUERIES`、`ROUNDS` 覆盖；改变参数后，manifest 会记录对应算法和种子。

只用已有 CSV 重建汇总，不需要重新运行基准：

```bash
python3 analyze.py results/raw/rounds.csv \
  --manifest data/manifest.json --results-dir results
```

如果 `data/` 已清理，先执行下面的命令重建相同数据，再分析：

```bash
python3 generate_inputs.py
python3 verify_inputs.py --data-dir data
```

绘图：

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/python analyze.py results/raw/rounds.csv \
  --manifest data/manifest.json --results-dir results \
  --plot results/ds-random-input-generation-runtime.svg
```

## 五类输入的精确定义

基础种子为 `20261222`。

| 输入 | 算法 |
|---|---|
| `uniform` | SplitMix64 产生伪随机数，用拒绝采样映射到 `[0,10000000)`，共 n 次 |
| `sorted` | 将 `uniform` 按升序排列，保留重复键 |
| `reverse` | 将 `uniform` 按降序排列，保留重复键 |
| `duplicate` | 前 90% 从 `0..99` 抽取，后 10% 从完整键域抽取，种子 `20261525`；再以种子 `20261526` 洗牌 |
| `skew` | 前 90% 从 `0..9` 抽取，后 10% 从完整键域抽取，种子 `20261625`；再以种子 `20261626` 洗牌 |

`sorted` 和 `reverse` 与 `uniform` 的键多重集合完全相同，只改变顺序。`duplicate` 与 `skew` 各自重新生成，不能与前三者视为同一多重集合；二者都有 90% 的热点绘制，区别在热点集合大小为 100 还是 10。

查询位置由独立的 Fisher–Yates 洗牌产生：先打乱 `0..n-1`，取前 200,000 个位置。五组输入使用完全相同的位置序列，因此每次查询都命中，但实际键和频率随各数据集变化。

## 测量口径

- `std::sort`：每轮先把原始输入复制到工作数组，只给排序调用计时；计时后检查升序并计算 FNV-1a 校验和。
- `unordered_map<uint32_t,uint32_t>`：每轮重新建表，先 `reserve(n)`，桶分配不进入构建计时；逐个 `insert_or_assign`，计时包含节点分配、哈希、探测和重复键赋值。
- 查询在构建之后单独计时，通过同一组原始数组位置执行 `find`，全部必须命中；值是该键最后一次插入的位置，查询返回值累加后消费。
- 每轮排序和哈希的先后顺序按轮次与分布轮换，分布的起始顺序也轮换。
- 每种输入先完整预热一次，再测 7 轮；报告中位数、中位数绝对偏差（MAD）、最小值和最大值，不删除离群轮。
- 计时使用 `CLOCK_MONOTONIC`，没有逐次插入计时，也没有扣除时钟读取开销。
- 最大桶链长度在查询计时结束后扫描，不进入查询耗时。

## 本次结果

2026-12-21 UTC 的 7 轮中位数：

| 输入 | 不同键 | 前 10 键占比 | 排序 ms | 哈希构建 ms | 查询 ns/次 |
|---|---:|---:|---:|---:|---:|
| uniform | 951,638 | 0.0040% | 94.393 | 363.814 | 246.28 |
| sorted | 951,638 | 0.0040% | 16.776 | 140.259 | 193.91 |
| reverse | 951,638 | 0.0040% | 14.567 | 138.386 | 199.52 |
| duplicate | 99,548 | 9.1612% | 51.094 | 34.179 | 34.14 |
| skew | 99,543 | 90.0000% | 44.016 | 33.550 | 60.26 |

完整最小值、最大值、MAD、比例和桶统计见 `results/summary.json` 与 `results/summary.csv`。逐轮记录在 `results/raw/rounds.csv`，完整控制台记录在 `results/run1.log`。

## 环境与边界

本次运行于 Docker Desktop 的 Ubuntu 24.04.5，x86_64，内核 `6.5.11-linuxkit`；CPU 报告为 Intel Core i7-9750H @ 2.60 GHz，容器可见 12 个 CPU，cgroup CPU、内存上限均为 `max`。编译器为 g++ 13.3.0，标准库为 libstdc++ 13，编译选项 `-std=c++17 -O2 -Wall -Wextra -Werror`。

没有绑核、隔离物理核、固定频率或采集 PMU。绝对耗时只代表这次共享容器运行；查询阶段的调度噪声较大，不能把中位数的所有差异都归因于分支预测、缓存或哈希冲突。`std::sort` 和 `unordered_map` 的结果也不能直接推广到其他标准库、键类型、负载因子、数据规模或真实业务查询分布。
