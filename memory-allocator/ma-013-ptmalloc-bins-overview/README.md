# ptmalloc bins 概览探针

**对应教程**：https://geek-doc.cn/memory-allocator/ptmalloc/ma-ptmalloc-bins-overview.html（上线后生效）

配合文章《ptmalloc bins 总览：尺寸边界与分配检查顺序》的实测程序，在 glibc 2.39 / x86_64 上观察 tcache、fastbin、unsorted bin、small/large bin 与 mmap 路径的行为差异。

## 文件

- `bins_probe.c`：C11 探针，打印 chunk 头部的 `prev_size`/`size`/P/M/A 字段与 `mallinfo2()` 聚合账本。
- `Makefile`：`-O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE`。
- `run.sh`：记录系统、编译器、glibc 包版本与源码行号核对结果，再编译运行探针，输出同时写入 `results/run1.log`。
- `results/run1.log`：一次完整运行的原始输出。

## 复现

```bash
# 可选：指向一份 glibc 2.39 源码树，用于核对 malloc/malloc.c 中的常量与入口行号
export GLIBC_SRC=/path/to/glibc-2.39
export GLIBC_SOURCE_PKG='glibc_2.39-0ubuntu8.13.dsc'
bash run.sh
```

不设置 `GLIBC_SRC` 时探针照常运行，只跳过源码行号核对。编译产物会在脚本退出时清理。

## 读输出的顺序

1. `tcache_lifo`：三次 64 B 释放后立刻重分配，验证每线程缓存的后进先出与 `mallinfo2()` 不把 tcache 计入空闲。
2. `fastbin_spill`：同尺寸释放填满每桶 7 块的 tcache 后溢出到 fastbin；排空 tcache 后再分配，验证 fastbin 的后进先出与回灌 tcache 的动作。
3. `unsorted_split`：2048 B 的释放先落 unsorted bin，日志对比释放前后后邻块的 `prev_size` 与 P 位；下一次 100 B 请求再从 large bin 切分所需尺寸并留下余块。
4. `mmap_bypass`：超过 mmap 阈值的请求直接走匿名映射，释放时归还内核，`hblks`/`hblkhd` 随之回落。
