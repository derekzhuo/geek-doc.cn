# ptmalloc small bin / large bin 机制探针

**对应教程**：https://geek-doc.cn/memory-allocator/ptmalloc/ma-ptmalloc-small-large-bins.html（上线后生效）

配合文章《ptmalloc small bin large bin：索引、fd/bk 双链表与复用路径》的实测程序。在 glibc 2.39 / x86_64 上观察 200 B 小请求（chunk 208 B）与 1584～1632 B 大请求（chunk 1600～1648 B）释放后先进 unsorted bin、再由大请求触发归档进 small bin / large bin 的全过程，读取空闲 chunk 用户区里的 `fd`、`bk`、`fd_nextsize`、`bk_nextsize`，并用 `mallinfo2` 对照记账。

## 文件

- `bins_probe.c`：C11 探针。按场景名运行，打印 `mallinfo2()` 字段、空闲 chunk 头与四个链表指针，并按源码规则校验链表关系。
- `Makefile`：`-O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE`。
- `run.sh`：记录系统、编译器、glibc 包版本与对照源码的常量/入口行号，再编译并运行 4 个场景，输出写入 `results/run1.log`。
- `results/run1.log`：一次完整运行的原始输出（内容 181 行，末尾附 `DONE lines=181`）。

## 复现

```bash
# 可选：指向一份 glibc 2.39 源码树，用于核对 malloc/malloc.c 中的常量与入口行号
export GLIBC_SRC=/path/to/glibc-2.39
export GLIBC_SOURCE_PKG='glibc_2.39-0ubuntu8.13.dsc'
bash run.sh
```

也可以在容器里执行：

```bash
docker run --rm --platform linux/amd64 \
  -v /path/to/glibc-2.39:/glibc-src:ro -v "$PWD":/work -w /work \
  -e GLIBC_SRC=/glibc-src -e GLIBC_SOURCE_PKG='glibc_2.39-0ubuntu8.13.dsc' \
  geek-eda:xv6 bash run.sh
```

不设置 `GLIBC_SRC` 时探针照常运行，只跳过源码行号核对。编译产物 `bins_probe` 会在脚本退出时清理。

单独运行某个场景：

```bash
make
GLIBC_TUNABLES=glibc.malloc.tcache_count=0 ./bins_probe smallbin_fifo
GLIBC_TUNABLES=glibc.malloc.tcache_count=0 ./bins_probe largebin_sort_nextsize
GLIBC_TUNABLES=glibc.malloc.tcache_count=0 ./bins_probe largebin_split
./bins_probe smallbin_tcache_stash      # 默认 tcache 每桶 7 块
```

## 读输出的顺序

1. `smallbin_fifo`（关闭 tcache）：3 个 200 B 请求（chunk 208 B，small bin 13）带 64 B guard 释放后先落 unsorted bin；`smallbin_head_delta=192` 表示链表头指针从 unsorted bin（bin 1）移到 small bin 13（`bin_at` 每跨一个桶差 16 B，12 个桶即 192 B）。随后 3 次 200 B 分配按 `t0`、`t1`、`t2` 的释放顺序返回，即 FIFO。
2. `largebin_sort_nextsize`（关闭 tcache）：4 块（chunk 1632、1600、1648、1632 重复）释放后在 unsorted bin 里 `fd_nextsize`/`bk_nextsize` 为 NULL；大请求归档到 large bin 73 后，`fd`/`bk` 按尺寸降序排列（1648→1632→1632→1600），`head_delta=1152`（72 个桶 × 16 B）；`fd_nextsize`/`bk_nextsize` 只保留每种尺寸一个代表，重复的 1632 块两个指针为 NULL。接着 1604 B 请求按 best-fit 命中 1632 档，但由于源码的“不删首个尺寸代表”规则，返回的是重复块 `L3`；1584 B 请求精确取走最小块 `L1` 并把跳表改指到剩余两块。
3. `largebin_split`（关闭 tcache）：3072 与 3120 两块归档到 large bin 96（`head_delta=1520`）；3076 B 请求（chunk 3088）切走 3120 块，余下 32 B 块落进 unsorted bin（`size=0x21`），随后 16 B 请求直接从该余块返回。
4. `smallbin_tcache_stash`（默认 tcache）：7 块 200 B 填满 tcache 时 `mallinfo2` 完全不变；再释放 3 块挤出到 unsorted bin 并归档到 small bin 13。10 次 200 B 分配中前 7 次按 LIFO 吃 tcache，第 8 次从 small bin 取最老的 `t0` 并把余下两块拉进 tcache（`ordblks` 从 4 回 1、`uordblks` 涨 624），第 9、10 次按 `t2`、`t1` 返回。

探针读取已释放块的用户区只用于观察分配器内部状态，依赖本次 glibc 2.39 / x86_64 的具体布局，不适合写进业务代码。
