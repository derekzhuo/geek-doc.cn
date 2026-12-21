# 内部碎片与外部碎片：同一分配器下的两组确定性序列

对应教程：https://geek-doc.cn/memory-allocator/fundamentals/ma-internal-external-fragmentation.html （教程上线后生效）

这个实验用 glibc 的固定分配序列区分两件经常被混在一起的事：

- **内部碎片**：调用方申请 41 B，`malloc_usable_size` 返回 56 B；多出来的 15 B 已经分配给该块，却不在调用方请求的字节数内。
- **外部碎片**：同样释放 1024 个 2048 B 请求块，交错释放留下 1024 个互邻但被存活块隔开的空闲 chunk，相邻释放则合并成一个大空闲块。随后申请 256 KiB，前者需要扩展 arena，后者直接复用已有空洞。

## 环境

本轮结果来自 `geek-eda:ccache` 容器：

- Ubuntu 24.04.5 LTS，x86-64，Linux 6.5.11-linuxkit
- gcc 13.3.0（Ubuntu 13.3.0-6ubuntu2~24.04.1）
- glibc 2.39（Ubuntu GLIBC 2.39-0ubuntu8.9）
- 页大小 4096 B，单线程进程

不同 glibc、其他分配器、不同线程缓存状态或不同请求尺寸会得到不同数值。这里的结论只适用于上述环境和本实验序列，不能当作所有 `malloc` 的固定开销。

## 复现

```bash
make
bash scripts/run.sh
```

保存完整日志：

```bash
set -o pipefail
bash scripts/run.sh 2>&1 | tee results/run1.log
```

在已有 Docker 镜像中复现：

```bash
docker run --rm -v "$PWD:/work" -w /work geek-eda:ccache \
  bash scripts/run.sh
```

程序通过 `mallopt(M_MMAP_THRESHOLD, 8 MiB)` 固定 mmap 阈值，使 256 KiB 对照请求留在堆 arena 中。它不需要 root，不修改内核参数，也不会耗尽内存。

## 序列与指标

| 模式 | 分配与释放顺序 | 主要读数 |
|---|---|---|
| `internal` | 连续申请 20000 个 41 B，全部写入后读取 usable size，再逐个释放 | 请求总量、usable 总量、块内余量、arena、RSS |
| `interleaved` | 申请 2048 个 2048 B，释放第 0、2、4……块，再申请并写入 256 KiB | 非顶部空闲字节、最大空闲 chunk、空闲块数量、arena 增量、RSS |
| `grouped` | 同样申请 2048 个，改为释放前 1024 个相邻块，再执行同一笔 256 KiB 申请 | 同上；相邻空闲块应发生合并 |
| `xml-*` | 只跑到释放完成，调用 `malloc_info` 导出空闲 chunk 尺寸 | 每个尺寸类的块数与 chunk 大小 |

`mallinfo2` 的主要字段按以下口径使用：

- `arena`：主线程 arena 当前向系统取得的空间，包含已分配和空闲部分，不等于 RSS。
- `uordblks`：正在使用的字节数；`fordblks`：空闲字节数。两者是分配器统计口径，不要直接当成对象请求总量。
- `keepcost`：arena 顶部可收缩的空闲空间。
- `ordblks`：普通空闲块数量；`smblks`、`fsmblks`：fastbin 的数量与字节数。
- `hblks`、`hblkhd`：mmap 块数量与字节数。

本实验把 `hole_bytes = fordblks - keepcost` 作为“非顶部空闲空间”的近似值；外部碎片对照中的请求尺寸不经过 fastbin，该值与 `malloc_info` 列出的空闲 chunk 总量一致。它不是跨分配器的标准指标。

另外定义一个只用于本次快照的空洞分散指数：

```text
F = 1 - 最大空闲 chunk 字节数 / 非顶部空闲 chunk 总字节数
```

`F` 越接近 1，表示空闲空间越分散；`F = 0` 表示所有非顶部空闲空间集中在一个 chunk。它不是“浪费掉的内存比例”，也不能预测任意后续请求是否成功。

## 本轮关键结果

内部碎片组：

- 20000 × 41 B = 820000 B 请求字节；
- 每块 usable = 56 B，合计 1120000 B；
- 块内余量合计 300000 B，约占 usable 总量的 26.79%；
- 全部释放后 arena 仍为 1511424 B，RSS 仍为 2944 KiB，说明 `free` 不等于立即把页面归还内核。

外部碎片组在释放完成后：

| 指标 | 交错释放 | 相邻释放 |
|---|---:|---:|
| 仍存活的 2048 B 请求块 | 1024 | 1024 |
| 非顶部空闲总量 | 2113536 B | 2113536 B |
| 最大空闲 chunk | 2064 B | 2113536 B |
| 空闲 chunk 数（不含顶部） | 1024 | 1 |
| 空洞分散指数 F | 99.9023% | 0% |
| 256 KiB 申请后的 arena 增量 | 315392 B（308 KiB） | 0 |
| 256 KiB 写入后的 RSS 增量 | 256 KiB | 0 |

交错序列并没有发生“分配失败”：堆仍可扩展，所以 glibc 向系统取得新空间。外部碎片的可观测后果是已有空洞无法满足这次连续的大请求，而不是 `malloc` 必然返回 NULL。若要观察失败，还需另设地址空间或内存限制，并单独记录 errno 与限制条件。

## 文件

- `src/fragmentation_probe.c`：确定性分配序列、procfs 读数与断言。
- `scripts/run.sh`：固定运行顺序，生成日志、CSV 和 `malloc_info` XML。
- `results/run1.log`：本轮完整输出。
- `results/metrics.csv`：各阶段的 `mallinfo2`、VmSize、VmRSS 数据。
- `results/free-chunks.csv`：释放后的空闲块总量、最大块、块数与分散指数。
- `results/malloc_info-*.xml`：`malloc_info` 原始输出。
