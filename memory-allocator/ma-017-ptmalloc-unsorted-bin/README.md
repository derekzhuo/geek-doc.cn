# ptmalloc unsorted bin 分配路径探针

**对应教程**：https://geek-doc.cn/memory-allocator/ptmalloc/ma-ptmalloc-unsorted-bin.html（上线后生效）

配合文章《ptmalloc unsorted bin 分配路径：free 入链、扫描分流与 last_remainder》的实测程序。在 glibc 2.39 / x86_64 上观察普通释放的 chunk 如何挂进 unsorted bin（`main_arena` 的 1 号桶），下一次 `malloc` 怎样从链尾扫描，并按情况精确命中、归档进 small bin / large bin（置 `binmap` 位）或切出 `last_remainder`。

## 文件

- `unsorted_probe.c`：C11 探针。按场景名运行，打印 `mallinfo2()` 字段、空闲 chunk 头与 `fd`/`bk`/`fd_nextsize`/`bk_nextsize`，并按源码规则校验链表、桶头偏移、`binmap` 与 `last_remainder`。
- `Makefile`：`-O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE`。
- `run.sh`：记录系统、编译器、glibc 包版本与对照源码的常量/入口行号，再编译并运行 5 个场景，输出写入 `results/run1.log`。
- `results/run1.log`：一次完整运行的原始输出（主体 214 行，末行附 `DONE lines=214`，文件共 215 行）。

## 复现

```bash
# 可选：指向一份 glibc 2.39 源码树（其下应有 malloc/malloc.c），用于核对常量与入口行号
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

不设置 `GLIBC_SRC` 时探针照常运行，只跳过源码行号核对。编译产物 `unsorted_probe` 会在脚本退出时清理。

单独运行某个场景：

```bash
make
GLIBC_TUNABLES=glibc.malloc.tcache_count=0 ./unsorted_probe unsorted_insert
GLIBC_TUNABLES=glibc.malloc.tcache_count=0 ./unsorted_probe exact_hit
GLIBC_TUNABLES=glibc.malloc.tcache_count=0 ./unsorted_probe archive_flow
GLIBC_TUNABLES=glibc.malloc.tcache_count=0 ./unsorted_probe last_remainder
./unsorted_probe tcache_gate            # 默认 tcache 每桶 7 块
```

## 读输出的顺序

1. `unsorted_insert`（关闭 tcache）：依次释放 200 B（chunk 208 B）、1584 B（chunk 1600 B）、3064 B（chunk 3072 B）三块，探针每次打印新插入块的 `fd`/`bk`。单个块释放后 `fd`/`bk` 都等于 unsorted 链头；再释放的块插到 `fd` 侧（新块 `fd` 指向上一个块，`bk` 指链头）。链头落在 libc 映射内（偏移 `0x204b20`），即 `main_arena` 的 1 号桶；大块在 unsorted bin 里 `fd_nextsize`/`bk_nextsize` 为 NULL；释放后后邻 guard 的 `prev_size` 写成 3072、P 位清零。
2. `exact_hit`（关闭 tcache）：释放 208 B 与 1600 B 两块后用 `malloc(200)`（nb=208）扫描，链尾最老的 208 B 块精确命中直接返回；1600 B 块仍留在 unsorted bin 里（`fd`/`bk` 都指链头）。再发 `malloc(1584)` 才命中它并清空 unsorted。
3. `archive_flow`（关闭 tcache）：释放 208 / 1600 / 1648 B 三块后用 `malloc(2900)`（nb=2912）触发扫描，尺寸不匹配的三块依次归档：208 B 进 small bin 13（桶头偏移 192 B）、1600 与 1648 B 进 large bin 73（桶头偏移 1152 B，`fd` 降序、`fd_nextsize`/`bk_nextsize` 互指）。`binmap` 归档前全 0，归档后 `w0=0x00002000`（13 号）、`w2=0x00000200`（73 号）。随后 `malloc(200)` 从 small bin 取回、`malloc(1584)` 与 `malloc(1632)` 从 large bin 按 best-fit 取回。
4. `last_remainder`（关闭 tcache）：释放 1600 B 块并用 `malloc(2900)` 把它归档到 large bin 73；再发 `malloc(200)`（nb=208），small bin 13 为空，靠 `binmap` 扫到 bin 73，从 1600 B 块切走 208 B，余下 1392 B 回 unsorted bin 并成为 `last_remainder`（`fd_nextsize`/`bk_nextsize` 置 NULL）。随后两次 `malloc(100)`（nb=112）都在 unsorted 扫描里直接命中 `last_remainder`，余块 1392 → 1280 → 1168，最后 `malloc(1160)`（nb=1168）精确取走剩余块。
5. `tcache_gate`（默认 tcache 每桶 7 块）：释放 200 B 块后 `mallinfo2` 四个字段纹丝不动（块留在 tcache）；释放 1584 B 块（chunk 1600 B，超出 tcache 覆盖的 chunk ≤1040 B）仍进 unsorted bin（`uordblks` 减 1600、`ordblks` 加 1、`fd`/`bk` 指 `main_arena` 链头）。随后 `malloc(200)` 从 tcache 取回、`malloc(1584)` 从 unsorted 精确取回。

探针读取已释放块的用户区和 `main_arena` 字段只用于观察分配器内部状态，依赖本次 glibc 2.39 / x86_64 的布局，不适合写进业务代码。
