# ptmalloc tcache 机制探针

**对应教程**：https://geek-doc.cn/memory-allocator/ptmalloc/ma-ptmalloc-tcache-mechanism.html（上线后生效）

配合文章《ptmalloc tcache 机制：每线程空闲链表、counts 与 key 检查》的实测程序，在 glibc 2.39 / x86_64 上观察每线程小块缓存的 `counts`、`entries`、LIFO 复用、每桶 7 块溢出与 key 检查边界。

## 文件

- `tcache_probe.c`：C11 探针。按场景名运行，从 `/proc/self/maps` 的 `[heap]` 区间回查 `tcache_perthread_struct`，打印 `counts[idx]`、`entries[idx]`、用户区 `next`/`key` 字段与 `mallinfo2()` 字段。
- `Makefile`：`-O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE`。
- `run.sh`：记录系统、编译器、glibc 包版本与源码行号核对结果，再编译并按独立进程运行六个场景，输出写入 `results/run1.log`。
- `results/run1.log`：一次完整运行的原始输出。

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

不设置 `GLIBC_SRC` 时探针照常运行，只跳过源码行号核对。编译产物 `tcache_probe` 会在脚本退出时清理。

单独运行某个场景：

```bash
make
./tcache_probe lifo
./tcache_probe fastbin
./tcache_probe unsorted
./tcache_probe key
./tcache_probe df_tcache    # 会主动触发 glibc 中止，放在独立进程观察
./tcache_probe df_fastbin   # 同上
```

## 读输出的顺序

1. `lifo`：三次 64 B 释放后立刻重分配，读 `counts[3]` 与 `entries[3]` 的变化，验证后进先出、`key` 写入与取回清零、`mallinfo2()` 字段不动。
2. `fastbin`：9 块 64 B，前 7 块填满 tcache 后后 2 块溢出到 fastbin；排空 tcache 再分配时观察 fastbin 链头返回与剩余块回灌 tcache。
3. `unsorted`：9 块 160 B，前 7 块进 tcache，第 8 块因超过 fastbin 上限进入 unsorted bin，并观察相邻块 `prev_size`/P 位与 `ordblks` 变化。
4. `key`：读出释放后写入的 `key` 并回填到用户区，再释放同一块，验证扫链找不到时不会误报 double free。
5. `df_tcache` / `df_fastbin`：在独立进程里构造两种重复释放，分别观察 `free(): double free detected in tcache 2` 与 `double free or corruption (fasttop)`。

探针直接读 `tcache_perthread_struct` 只用于观察分配器内部状态，依赖本次 glibc 2.39 / x86_64 的具体布局，不适合写进业务代码。
