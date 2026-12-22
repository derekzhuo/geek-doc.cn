# mallinfo2 堆记账阶段实验

**对应教程**：https://geek-doc.cn/memory-allocator/measurement/ma-mallinfo2-heap-accounting.html（上线后生效）

本实验用固定的分配、释放、再次分配和 `malloc_trim(0)` 序列观察 glibc 的 `mallinfo2()` 字段。三个场景分别运行在独立的单线程进程中，采样阶段同时记录仍存活指针的请求字节数与 `malloc_usable_size()`，用于区分“存活对象”“可用字节”“分配区记账”和“mmap 映射”。

## 环境与要求

- Linux x86_64，glibc 2.33 或更新版本；本次实测为 Ubuntu 24.04.5、glibc 2.39、gcc 13.3.0。
- 需要 `gcc`、`make` 和 Bash；Debian/Ubuntu 可安装 `build-essential`。不依赖第三方库。
- 每个场景先分配并保留一个 64 B 预热对象，再采集基线；该对象计入 `uordblks`，但不计入各阶段的测试对象 `live_count`。

## 复现

```bash
make clean
bash run.sh
```

也可以单独运行一个场景：

```bash
set -e
make
mkdir -p results
./ma_mallinfo2_probe small results/mallinfo-small.csv
./ma_mallinfo2_probe unsorted results/mallinfo-unsorted.csv
./ma_mallinfo2_probe mmap results/mallinfo-mmap.csv
```

程序退出码为 0 表示场景内检查全部通过；退出码 1 表示存在失败的检查项。检查包含本实验序列下的字段恒等式、tcache/fastbin 变化、相邻空闲块合并、top chunk 和 mmap 记账。它们不是跨 glibc 版本、跨线程或任意分配序列的通用断言。

## 场景

| 场景 | 操作序列 | 主要观察点 |
|---|---|---|
| `small` | 64 B 对象先分配 8 个，再分配 24 个；先释放 7 个，再释放 25 个；先取回 1 个，再从下标 1 开始取回 7 个，累计 8 个；再次释放这 8 个，最后 trim | tcache 不改变 `mallinfo2` 的分配区总量；fastbin 使 `smblks`、`fsmblks` 增加；再次分配可能触发 tcache stash；trim 后仍有 tcache 块被计入 `uordblks` |
| `unsorted` | 16 个 1024 B 对象；先释放 7 个，再释放连续的 8 个，最后释放剩余 1 个；trim | 普通空闲块合并与 top 合并会改变 `ordblks`、`fordblks`、`keepcost`；trim 不改变 `uordblks` |
| `mmap` | 分配、释放两个 2 MiB 对象 | `hblks`、`hblkhd` 独立变化；本次序列中 `arena`、`uordblks`、`fordblks`、`keepcost` 不变 |

释放顺序是固定的。`small` 中前 7 个指针单独保存，用于核对再次分配时的 tcache 复用；后续分配、释放仍按原数组下标执行。

## 数据文件

- `results/mallinfo-small.csv`：64 B 小对象的 9 个阶段。
- `results/mallinfo-unsorted.csv`：1024 B 对象的 6 个阶段。
- `results/mallinfo-mmap.csv`：2 MiB 映射的 5 个阶段。
- `results/run1.log`：2026-12-22 UTC 的一次完整控制台输出，包含环境、逐阶段字段和检查汇总。

CSV 中 `live_requested` 与 `live_usable` 只统计当前仍存活的测试对象，不包含预热对象；`uordblks` 是分配区口径，两者不能直接相减后解释为某种确定的泄漏量。`op_rc` 在 trim 阶段保存 `malloc_trim(0)` 的返回值，其他阶段为 0。

## 结果边界

本次运行的基线为 `arena=135168`、`uordblks=736`、`fordblks=134432`、`keepcost=134432`，top chunk 是基线中唯一的空闲区域。小对象场景实测 chunk 增量为 80 B，1024 B 对象场景为 1040 B；这些数值只适用于本次 glibc、x86_64 和请求尺寸组合。

三个场景共执行 183 项检查，失败 0。结论仅覆盖该环境下的单线程主分配区和上述固定序列；没有测试多线程 arena、多轮分配、不同 tcache 容量、不同 mmap 阈值或其他 glibc 版本，不能把一次读数外推成进程总内存、存活对象总字节或跨版本稳定公式。
