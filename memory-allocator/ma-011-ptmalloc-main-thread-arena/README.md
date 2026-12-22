# ptmalloc 主 arena 与线程 arena 实验

**对应教程**：https://geek-doc.cn/memory-allocator/ptmalloc/ma-ptmalloc-main-thread-arena.html（上线后生效）

这个实验用四波并发线程观察 glibc ptmalloc 的 arena 创建、复用和线程退出后的保留情况。每波线程先进行小对象分配与释放，再同时持有 32 个 4096 B 块；主线程在它们暂停时采集 `malloc_stats()`，释放并 join 后再次采集。实验分别在不设置 `MALLOC_ARENA_MAX` 和设置为 4 的两个独立进程中运行。

## 环境与要求

- Linux x86_64，支持 pthread barrier。
- glibc 2.39；其他版本的 arena 上限、heap 大小和统计输出可能不同。
- gcc 与 GNU make，无第三方库依赖。
- 本次实测：Ubuntu 24.04.5 LTS、glibc 2.39-0ubuntu8.9、gcc 13.3.0、12 个可见 CPU、页大小 4096 B。

## 复现

```bash
make clean
bash run.sh
```

`run.sh` 会先删除旧的可执行文件并重新编译，只有编译成功且新文件可执行时才运行实验。两个场景的完整标准输出和标准错误写入 `results/run1.log`，随后生成逐 Arena CSV 与轮次汇总。

也可以手动运行：

```bash
make
mkdir -p results
env -u MALLOC_ARENA_MAX ./ma_ptmalloc_arena default \
    results/default-maps.txt results/default-malloc-info.xml
MALLOC_ARENA_MAX=4 ./ma_ptmalloc_arena arena_max4 \
    results/arena_max4-maps.txt results/arena_max4-malloc-info.xml
```

程序退出码 0 表示所有工作线程都完成、持有指针非空且首字节模式检查通过；退出码 1 表示存在检查失败。`malloc_info()` 和 maps 导出失败也会计入失败数。

## 线程时序

四波分别使用 4、8、24、110 个工作线程，上一波全部 join 后才启动下一波，因此不会把不同波次的线程叠加在一起。

1. 所有工作线程通过起始 barrier 后，执行 80 轮、每轮 8 个小对象的分配、写入和释放。
2. 每个线程分配并写入 32 个 4096 B 块，然后在完成 barrier 处暂停。
3. 主线程检查本轮指针和首字节，输出 active 阶段的 `malloc_stats()`；最后一波还保存 maps 与 `malloc_info` XML。
4. 主线程放行，工作线程释放全部持有块并退出；join 完成后输出 joined 阶段统计。

主线程另外持有一个 4096 B 块。日志中的 `held_blocks` 和 `held_requested` 只统计当前波次的工作线程，不包含主线程这块内存。

## 结果文件

- `results/run1.log`：2026-12-22 UTC 的一次完整运行，包含环境、两轮场景的全部 Arena 统计、maps/XML 导出结果和最终汇总。末尾的 `ARENA_SUMMARY` 是运行结束后从原始统计生成的 CSV 摘要。
- `results/arena-rounds.csv`：304 条逐 Arena 记录，字段为模式、轮次、阶段、线程数、Arena 编号、system bytes 和 in use bytes。
- `results/arena-summary.csv`：18 个“场景 × active/joined”轮次的 Arena 数量与字节求和。
- `results/default-maps.txt`、`results/arena_max4-maps.txt`：最后一波 active 时刻的 `/proc/self/maps` 原文。
- `results/default-malloc-info.xml`、`results/arena_max4-malloc-info.xml`：同一暂停区间的 `malloc_info(0, ...)` 输出，可查看每个 Arena 的 `system` 和非主 Arena 的 `subheaps`。

`arena-rounds.csv` 的字节列来自每个 Arena 后面的两行统计。`arena-summary.csv` 的求和不包含 `Total (incl. mmap)` 中另行计入的 `mp_.mmapped_mem`；本次各轮 `max mmap regions` 均为 0，所以这些轮次的求和与 Total 的 system/in use 数值一致，但两个字段在概念上不能混用。

## 本次观察

| 场景 | 4 线程 | 8 线程 | 24 线程 | 110 线程 |
|---|---:|---:|---:|---:|
| 默认配置：active Arena 总数 | 5 | 9 | 25 | 96 |
| 默认配置：joined Arena 总数 | 5 | 9 | 25 | 96 |
| `MALLOC_ARENA_MAX=4`：active/joined 总数 | 4 | 4 | 4 | 4 |

Arena 总数包含 `Arena 0`。默认配置下，110 个工作线程对应 96 个 Arena，而不是 110 个；所有工作线程 join 后数量也没有下降。两个场景各执行 146 次工作线程运行、检查 4672 个持有指针及首字节，失败数均为 0。

最后一波的 XML 中，默认配置的 95 个非主 Arena 都报告 `subheaps=1`，上限为 4 的配置中 3 个非主 Arena 也都为 1。本次没有观察到一个 Arena 链接多个 subheap 的实例。

## 解释边界

这些数字只覆盖上述 glibc、CPU 可见数量和固定分配序列。Arena 编号是 `malloc_stats()` 遍历全局链表时生成的序号，不是线程 ID；全局 Arena 数也不能由 maps 中某个大小的区间数量直接推出。

`system bytes` 是分配器从系统取得并记账的空间，`in use bytes` 是 ptmalloc 的 chunk 统计，二者都不是进程 RSS，也不是调用方请求字节之和。线程退出后 Arena 仍可能留在全局链表和 free list 中，非零统计不代表仍有业务对象存活。

glibc 2.39 的机制核对以官方 `glibc-2.39` 标签中的 `malloc/arena.c` 和 `malloc/malloc.c` 为准。Ubuntu 的 `2.39-0ubuntu8.9` 可能包含发行版修改，这里没有逐项审计这些补丁；源码路径、实测计数和针对本次序列的推断应分开使用。
