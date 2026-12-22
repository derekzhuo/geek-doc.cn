# ptmalloc fastbin 机制探针

**对应教程**：https://geek-doc.cn/memory-allocator/ptmalloc/ma-ptmalloc-fastbins.html（上线后生效）

配合文章《ptmalloc fastbin 机制：fd 链编码、malloc_consolidate 触发与 double free 边界》的实测程序，在 glibc 2.39 / x86_64 上观察 64 B 小对象绕过已满的 tcache 落入 fastbin、fastbin 的 LIFO 返回顺序、fastbin 块的 fd 编码与 `mallinfo2` 字段，以及大请求、`malloc_trim` 触发的 `malloc_consolidate` 和 fasttop 检查的边界。

## 文件

- `fastbin_probe.c`：C11 探针。按场景名运行，打印 `mallinfo2()` 字段、被释放 chunk 头部与 fastbin 用户区前 8 B 的 fd 编码，用于核对 fastbin 链。
- `Makefile`：`-O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE`。
- `run.sh`：记录系统、编译器、glibc 包版本与对照源码核对的常量行号，再编译并按独立进程运行各场景，输出写入 `results/run1.log`。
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

不设置 `GLIBC_SRC` 时探针照常运行，只跳过源码行号核对。编译产物 `fastbin_probe` 会在脚本退出时清理。

单独运行某个场景：

```bash
make
./fastbin_probe spill
./fastbin_probe lifo
./fastbin_probe consolidate_large
./fastbin_probe trim
GLIBC_TUNABLES=glibc.malloc.tcache_count=0 ./fastbin_probe lifo_pure
./fastbin_probe df_fastbin    # 会主动触发 glibc 中止，放在独立进程观察
./fastbin_probe df_nonhead    # fastbin 非链头重复释放，放在独立进程观察
```

## 读输出的顺序

1. `spill`：9 块 64 B，前 7 块填满 tcache 后第 8、9 块落进 fastbin；`smblks` 与 `fsmblks` 随每次释放加 1 与 80，`ordblks` 仍是 1；`FDBIN` 行核对 fd 的 `PROTECT_PTR` 编码与相邻 top chunk 的 P 位保持 1。
2. `lifo`：tcache 满后 3 块进 fastbin（链为 `f9→f8→f7`）；排空 tcache 后再分配，先返回 fastbin 链头 `f9`，同时把剩余的 `f8`、`f7` 回灌 tcache，随后两次返回 `f7`、`f8`。
3. `lifo_pure`：设置 `GLIBC_TUNABLES=glibc.malloc.tcache_count=0` 后 3 块直接进 fastbin，分配按 `p2`、`p1`、`p0` 的纯 LIFO 顺序返回。
4. `consolidate_large`：3 个被 guard 隔开的 64 B 块留在 fastbin 时发一个 1024 B 请求（`nb=1040`），`smblks`/`fsmblks` 归零、`ordblks` 从 1 变 4，随后 3 次 64 B 分配把刚合并进常规桶的块取回。
5. `trim`：同样布置 fastbin 块后调用 `malloc_trim(0)`，`smblks`/`fsmblks` 归零、`ordblks=4`，`arena` 从 135168 缩到 8192。
6. `df_fastbin`：tcache 满后 fastbin 链头重复释放，打印 `double free or corruption (fasttop)` 并以 rc=134 退出。
7. `df_nonhead`：释放 `p`、释放 `r`、再释放 `p`，第二次 `free(p)` 时链头是 `r`，fasttop 检查未命中；随后 `p` 与 `r` 各被分配两次。

探针读取已释放块的用户区与头部字段只用于观察分配器内部状态，依赖本次 glibc 2.39 / x86_64 的具体布局，不适合写进业务代码。
