# malloc_usable_size 尺寸取整实验

对应教程：https://geek-doc.cn/memory-allocator/fundamentals/ma-malloc-usable-size-rounding.html （教程上线后生效）

这个实验扫描 1–4096 B 的每个请求尺寸，记录 `malloc_usable_size`、请求与可用容量之差，以及返回地址相对 `max_align_t` 对齐模数的余数。它回答三个问题：

1. glibc 怎样把连续的请求尺寸映射成离散的可用尺寸；
2. 对齐和块尺寸取整会留下多少请求级内部余量；
3. 为什么 `malloc_usable_size` 的读数只能代表当前实现、当前指针和调用时刻。

## 环境

- 容器镜像：`geek-eda:ccache`，不重新构建或拉取镜像
- 系统：Ubuntu 24.04.5 LTS，x86-64
- gcc：13.3.0
- glibc：2.39（Ubuntu GLIBC 2.39-0ubuntu8.9）
- 页大小：4096 B
- 编译选项：`-O2 -g -Wall -Wextra -Werror -std=c11`

这些数字只代表上述 x86-64 glibc 环境。其他 glibc 版本、架构、内存标记配置、分配器或操作系统可能有不同的块尺寸、对齐和返回值，不能把本实验的阶梯当成通用常数。

## 复现

在本目录执行：

```bash
make
bash scripts/run.sh
```

保存完整终端输出：

```bash
set -o pipefail
bash scripts/run.sh 2>&1 | tee results/run1.log
```

使用已有容器镜像复现：

```bash
docker run --rm -v "$PWD:/work" -w /work geek-eda:ccache bash scripts/run.sh
```

`run.sh` 会记录系统与工具版本，编译探针，扫描全部 4096 个请求尺寸，再在独立进程中检查一次 `malloc(100)`。最后输出的 `CHECKS assertions=12288 failed=0` 表示 4096 次分配的非空、`usable >= requested` 和指针对齐检查均通过。

## 数据文件

- `results/run1.log`：环境、26 个关键尺寸、256 个连续档位区间、汇总数据与断言结果。
- `results/size-scan.csv`：4096 行逐字节扫描数据，列为 `requested,usable,slack,ptr_mod_max_align`。

扫描时同时保留所有分配，避免释放和复用改变观察对象；查询完成后统一释放。`slack` 的定义是 `usable - requested`，表示当前已分配块中未被请求尺寸覆盖的可用字节，不包含 chunk 管理头、其他 arena 元数据、堆段对齐、页取整和外部碎片，也不等于 RSS 增量。

`CLASS req=start..end usable=N` 是根据连续请求的相同返回值整理出的观察区间，不声称每个区间都对应一条独立的 tcache 或 small bin 链表。

## 本轮结果摘要

| requested | usable | slack |
|---:|---:|---:|
| 1 | 24 | 23 |
| 24 | 24 | 0 |
| 25 | 40 | 15 |
| 40 | 40 | 0 |
| 41 | 56 | 15 |
| 100 | 104 | 4 |
| 4088 | 4088 | 0 |
| 4089 | 4104 | 15 |
| 4096 | 4104 | 8 |

汇总结果：

- 共观察到 256 个可用尺寸档位，255 次档位上升全部为 16 B，没有其他步长或回退。
- 1–24 B 是首个档位，`usable=24`；25–40 B 为下一档，`usable=40`。
- 全部请求的 `requested` 合计 8390656 B，`usable` 合计 8421504 B，差额 30848 B，平均每个请求 7.531250 B。这个平均值只是对 1–4096 B 均匀扫描的算术结果，不是真实业务负载的开销率。
- 255 个请求的 `slack=0`，3841 个请求有正余量；最大余量为 23 B，出现在 `requested=1`。
- 所有返回指针相对 `max_align_t` 的 16 B 模数都为 0。

## 接口边界

`malloc_usable_size` 是 GNU 扩展，不是 C 标准为可移植程序保证的容量查询接口；不同系统和分配器的声明、可用性与语义需要分别核对。对有效分配指针，它可用于诊断和统计，但返回值可能大于请求值，且依赖当前实现。

不要把额外余量当成已经获准使用的扩容空间，也不要用它替代 `realloc`、推断下一次指针地址、计算进程 RSS 或设计跨分配器的对象布局。指针释放后不得再传给该函数；返回值也只在调用时和当前分配仍然有效时有意义。
