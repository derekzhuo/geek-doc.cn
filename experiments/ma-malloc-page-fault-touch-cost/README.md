# malloc 缺页与首次触碰成本实验

**对应教程**：https://geek-doc.cn/memory-allocator/fundamentals/ma-malloc-page-fault-touch-cost.html （随站点发布生效）

这个实验用 64 MiB 缓冲区观察 `malloc`、首次写入和驻留内存之间的区别。每个样本都是独立的新进程，避免同一进程第二次访问时页面已经驻留。

## 三组写入方式

- `malloc`：只分配，不写缓冲区。
- `memset`：用 `memset` 写满整个 64 MiB。
- `page`：每隔一个系统页大小写 1 字节，共遍历 16384 个页步长。

每种方式分别在默认透明大页（THP）和 `MADV_NOHUGEPAGE` 下运行。程序通过 `/proc/self/stat` 读取 `minflt`、`majflt`，通过 `/proc/self/statm` 读取虚拟页和常驻页，并在分配、写入两个阶段分别记账。`AnonHugePages` 来自 `/proc/self/smaps_rollup`。

## 复现

Linux 环境，需要 C11 编译器、GNU make、bash 和 awk：

```bash
make
bash run.sh
```

默认每组 9 个进程。可以调整重复次数：

```bash
REPS=15 bash run.sh
```

只跑一种 THP 口径：

```bash
bash run.sh default
bash run.sh nohuge
```

单独运行一个样本：

```bash
make
./bin/malloc_touch memset default
./bin/malloc_touch page nohuge
```

原始输出写入 `results/<thp>-<scenario>.log`，完整运行记录为 `results/run1.log`。`MEDIAN` 行是每组 9 个样本的中位数，`CHECK` 行检查虚拟空间增长、首次写入后的缺页与常驻页变化，以及 major fault 是否为 0。

## 本次环境与结论边界

记录日期：2026-12-21。

- x86_64，Ubuntu 24.04
- gcc 13.3.0，glibc 2.39
- Linux 内核 6.5.11-linuxkit
- 基础页大小 4096 字节
- THP 配置为 `[always] madvise never`
- 编译参数 `-O2 -std=c11 -Wall -Wextra -Wpedantic`

64 MiB 大于本次 glibc 的动态 mmap 分配阈值，因此这些样本走大块匿名映射路径；不要把这里的 malloc 耗时套用到小对象或 arena 复用。所有样本的 major fault 都是 0，所以本实验只覆盖匿名页首次建立映射的 minor fault，不覆盖磁盘换入、文件页缺页或 swap 后重新缺页。

`memset` 与逐页写的用户态写入量不同，二者的耗时差不能全部归因于缺页次数。`malloc` 组的 `touch_ms` 只包含空分支和计时开销，不表示一次内存访问的延迟。THP 下的 minor fault 计数也不等于实际分配的大页数量；请同时查看 `AnonHugePages` 和 RSS，不要用页步长循环次数替代内核计数。
