# std::vector 与 std::list 头/中/尾插删成本实测

**对应教程**：https://geek-doc.cn/data-structures/intermediate/ds-vector-insert-erase-cost.html（上线后生效）

用 C++17 在 100,000 和 1,000,000 两个规模上，对 `std::vector<uint64_t>` 与 `std::list<uint64_t>` 的头部、中部、尾部插入和删除做 5 轮计时，并按固定位置索引扫描两种容器的交叉点。

## 测量口径

- 元素类型为 `uint64_t`（平凡可复制），vector 的区间搬移走 `memmove` 快路径。
- 每一轮在固定索引 `idx` 上做 300 次「插入 + 删除」配对，执行后容器长度回到 `n`；`idx` 对头部取 0、中部取 `n/2`、尾部取 `n`。
- vector 预先 `reserve(n + 300)`，因此尾部插入不触发扩容；计时只覆盖定位、插入或删除本身。
- list 使用 `begin()` 加 `std::advance` 按下标定位，定位耗时计入操作；这反映「按下标插入」的真实代价，而不是已持有迭代器时的 O(1) 插入。
- vector 的逻辑搬移次数按 `(n - idx)` 每次累加；list 的节点遍历次数按 `idx` 每次累加。两者均来自确定性索引序列，没有插桩拷贝构造。

## 目录

```text
src/bench.cpp             C++17 基准程序（main 主测 + sweep 位置扫描）
Makefile                  构建与分模式运行
run.sh                    完整复现，输出环境、编译命令、汇总与 CSV
results/main-5rounds.csv  2 规模 x 3 位置 x 2 容器 x 5 轮逐轮数据
results/sweep-3rounds.csv 位置扫描逐轮数据（3 轮）
results/run.log           本次完整控制台输出
ds_vector_insert_erase_cost.py  由两份 CSV 生成正文实测图的绘图脚本
```

CSV 列说明：`insert_ns_per_op`、`erase_ns_per_op`、`pair_ns_per_op` 是每轮均值（纳秒/次）；`insert_moves`、`erase_moves` 是 vector 累计搬移元素数；`insert_traversal`、`erase_traversal` 是 list 累计遍历节点数；`checksum` 是每轮结束后的内容校验和，用于确认插入删除配对没有改变原有元素。

## 复现图表

`ds_vector_insert_erase_cost.py` 只读取 `results/` 下的两份 CSV，不含写死的数值，依赖 Python 3 与 matplotlib：

```bash
python3 ds_vector_insert_erase_cost.py \
  --results-dir results \
  --output ds-vector-insert-erase-cost.svg
```

## 快速复现

需要 C++17 编译器（推荐 GCC 13）、Bash 和 make。

```bash
bash run.sh
```

也可分步执行：

```bash
make test     # 构建并跑 main 5 轮与 sweep 3 轮
make sweep    # 只跑位置扫描
make clean    # 删除 build/ 中的二进制
```

在已有 `geek-eda:ccache` 或 `geek-eda:xv6` 镜像的机器上：

```bash
docker run --rm --platform linux/amd64 \
  -v "$PWD:/work" -w /work geek-eda:xv6 \
  bash run.sh
```

## 适用范围

结果是 Ubuntu 24.04.5 LTS、x86_64、GCC 13.3.0、`-O2` 下的一次实测，容器镜像运行于 macOS 宿主的 Linux 虚拟机（内核 `6.5.11-linuxkit`）。切换 CPU、编译器版本、标准库实现、元素类型或定位策略（例如已持有 list 迭代器）都会改变数值和交叉位置，不能直接套用这里的百分比边界。
