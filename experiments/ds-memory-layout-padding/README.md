# 结构体对齐与填充实验

**对应教程**：https://geek-doc.cn/data-structures/intermediate/ds-memory-layout-padding.html

同样的五个字段按三种顺序排列，用 `offsetof`、`sizeof` 和 `alignof` 观察偏移、内部空洞与尾部填充，并比较数组在相同记录数、相同名义内存跨度下的扫描耗时。

## 目录

- `src/layouts.h`：三种字段顺序，字段集合完全相同。
- `src/layout_check.c`：输出真实偏移、大小和对齐值。
- `src/test_layouts.cpp`：检查字段偏移、对象大小、赋值保持和数组步长。
- `src/benchmark.cpp`：热点字段扫描与全字段扫描，保留每轮耗时和校验和。
- `scripts/run-all.sh`：构建、正确性检查、sanitizer 和两组正式测量。
- `results/run1.log`：环境、布局和九轮中位数汇总。
- `results/raw/`：每个结构体每一轮的原始记录、编译日志和 sanitizer 日志。
- `results/SHA256SUMS`：原始结果文件校验值。

## 复现

需要支持 C11/C++17 的 GCC 或 G++，以及 GNU Make。在本目录执行：

```bash
make clean
make test
make sanitize
bash scripts/run-all.sh
```

已有 `geek-eda:ccache` 镜像的环境可直接在本目录运行：

```bash
docker run --rm -v "$PWD":/exp -w /exp geek-eda:ccache \
  bash -lc 'bash scripts/run-all.sh'
```

正式参数为 `-O2 -g`，C 使用 `-std=c11`，C++ 使用 `-std=c++17`，并开启 `-Wall -Wextra -Werror -Wpedantic`。`sanitize` 目标另用 AddressSanitizer 和 UndefinedBehaviorSanitizer 检查小规模运行。

## 真实布局

| 布局 | timestamp / reading / status / flags / kind 偏移 | sizeof | alignof |
|---|---|---:|---:|
| Ordered | 0 / 8 / 16 / 20 / 22 | 24 B | 8 B |
| Interleaved | 8 / 24 / 20 / 16 / 0 | 32 B | 8 B |
| Scattered | 8 / 24 / 0 / 16 / 32 | 40 B | 8 B |

`Ordered` 只在末尾保留 1 字节填充；`Interleaved` 和 `Scattered` 的字段之间出现更多空洞。数组相邻元素的步长就是 `sizeof`，不是五个字段大小的直接相加。

## 测量方法

每种布局分配独立数组，起始地址按 64 字节对齐。输入在计时前初始化，每轮按轮换顺序执行，先扫描 `timestamp`，再读取全部五个字段。每轮检查校验和，计算结果通过内联汇编固定，避免整个归约循环被优化删除。

正式运行使用 4,000,000 条记录、9 轮、每种扫描一次预热。中位数是排序后的第 5 个样本，同时保留最小值和最大值。

- `same_n`：三组都是 4,000,000 条，名义数组跨度分别为 96,000,000、128,000,000、160,000,000 字节。
- `equal_span`：三组名义数组跨度都为 96,000,000 字节，记录数分别为 4,000,000、3,000,000、2,400,000。

`span_gib_per_s` 是用整个数组跨度除以墙钟时间得到的名义值，不是 PMU 测得的内存带宽。热点扫描只读取 `timestamp`，并不会读取每个结构的全部字节。

## 相同记录数结果

环境为 Linux x86_64，Intel Core i7-9750H @ 2.60 GHz，GCC/G++ 13.3.0。下表为 9 轮中位数。

| 布局 | sizeof | 热点总耗时 | 热点 ns/条 | 热点百万条/s | 全字段总耗时 | 全字段 ns/条 | 全字段百万条/s |
|---|---:|---:|---:|---:|---:|---:|---:|
| Ordered | 24 B | 10.356 ms | 2.589 | 386.254 | 14.708 ms | 3.677 | 271.960 |
| Interleaved | 32 B | 12.102 ms | 3.026 | 330.522 | 15.201 ms | 3.800 | 263.148 |
| Scattered | 40 B | 14.515 ms | 3.629 | 275.575 | 19.071 ms | 4.768 | 209.743 |

热点扫描中，`Interleaved` 和 `Scattered` 的中位总耗时分别比 `Ordered` 高约 16.9% 和 40.2%。全字段扫描中，`Interleaved` 只高约 3.3%，且轮次范围与其他组明显重叠，不能把这点差异解释成稳定的缓存因果。

总耗时的最小–最大范围如下，单位为纳秒：

| 布局 | 热点 min–max | 全字段 min–max |
|---|---:|---:|
| Ordered | 7,732,179–13,320,561 | 12,248,190–21,748,038 |
| Interleaved | 9,939,559–15,957,671 | 13,507,537–23,657,600 |
| Scattered | 13,367,236–17,825,328 | 14,729,761–27,187,434 |

## 相同名义跨度结果

| 布局 | 记录数 | 热点总耗时 | 热点 ns/条 | 全字段总耗时 | 全字段 ns/条 |
|---|---:|---:|---:|---:|---:|
| Ordered | 4,000,000 | 8.982 ms | 2.245 | 14.802 ms | 3.700 |
| Interleaved | 3,000,000 | 10.587 ms | 3.529 | 17.194 ms | 5.731 |
| Scattered | 2,400,000 | 11.422 ms | 4.759 | 14.492 ms | 6.038 |

相同跨度不等于完成相同业务工作量。`Scattered` 全字段扫描的中位总耗时略低于 `Ordered`，但只处理 2,400,000 条而不是 4,000,000 条；它的每条记录成本更高。固定记录数时应看 `same_n`，固定内存容量并遍历所有槽位时才参考 `equal_span`。

## 边界

本次容器没有提供可调用的 `clang++`，因此不报告 Clang 版本或 Clang 性能数据。运行环境未绑核、未隔离宿主，也没有采集缓存未命中、PMU、CPU 频率和页错误计数；样本中位数不是置信区间。

这些结果只适用于当前字段集合、顺序、初始化数据、扫描循环、编译器和共享容器环境。它们没有测量多线程伪共享，也没有测量 packed、跨网络序列化或其他架构上的 ABI。伪共享需要另外设计多线程写同一缓存行的实验，不能用本目录的单线程数据推算收益。
