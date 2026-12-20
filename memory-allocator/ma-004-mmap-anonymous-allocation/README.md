# MA004 mmap 匿名分配：阈值边界、释放归还与动态阈值

对应教程：https://geek-doc.cn/memory-allocator/fundamentals/ma-mmap-anonymous-allocation.html （教程上线后生效）

本实验用一个不经过 stdio 的小探针 `mmap_probe`，在同一个 Linux 进程模型里观察 glibc `malloc` 的三个问题：

1. 请求尺寸跨过匿名映射路径的边界时，返回指针落在 `[heap]` 还是无文件路径的匿名 `rw-p` VMA；
2. `free` 之后该地址是否仍被 VMA 覆盖，以及进程 VmSize 是否回落；
3. 释放一块 mmap chunk 后，同样大小的下一次请求是否改走堆；`mallopt(M_MMAP_THRESHOLD, ...)` 固定阈值后行为是否变化。

## 环境

- Linux 容器（Docker）`geek-eda:ccache`：Ubuntu 24.04.5 LTS，x86-64，内核 `Linux 6.5.11-linuxkit x86_64`
- gcc 13.3.0（`-O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE`），glibc 2.39（Ubuntu GLIBC 2.39-0ubuntu8.9）
- 页大小 4096 B（由 `getconf PAGESIZE` 记录）

不同 glibc、内核、容器运行时、预热历史和分配序列的阈值与释放行为可能不同，本文数字只代表上述环境。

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

在 Docker 中复现：

```bash
docker run --rm -v "$PWD:/work" -w /work geek-eda:ccache bash -lc 'bash scripts/run.sh'
```

`scripts/run.sh` 先记录日期、内核、发行版、gcc、glibc 与页大小，再执行四组场景：

| 场景 | 命令 | 观察内容 |
|---|---|---|
| 冷启动 | `./mmap_probe cold 204800` | 不做 16 B 预热时，首次大请求为什么同时留下 `[heap]` |
| 尺寸扫描 | `./mmap_probe one <bytes>` | 每个尺寸在独立进程内先预热 16 B，再用 `maps` 定位返回指针并检查 `free` 后映射 |
| 动态阈值 | `./mmap_probe dynamic 204800 262144` | mmap chunk 释放后同尺寸再次申请落点变化，更大尺寸继续按需升阈值 |
| 固定阈值 | `./mmap_probe pinned 307200 204800`、`./mmap_probe pinned 307200 327680` | `mallopt` 设定后低于/高于阈值的请求落点，释放后重复申请是否保持 |

`cold`、`one`、`dynamic`、`pinned` 的 CHECK 行给出逐项断言，全部通过时进程退出码为 0；最后一轮共 75 项检查、0 失败，原始输出见 `results/run1.log`。

## 方法说明

- 探针只使用 `open`、`read`、`write` 和静态缓冲区访问 procfs 与拼接输出，不调用 stdio 格式化代码，避免输出函数自身的分配干扰基线；VMA 判断依据 `/proc/self/maps` 的区间与路径字段（`[heap]`、空路径 `rw-p` 匿名映射）。
- `free` 后只把指针地址当作整数与 maps 比较，不解引用已释放内存。
- 先做 16 B 预热是因为冷启动的首次 `malloc` 会初始化分配器内部结构并把 `[heap]` 扩到 132 KiB；若把这一步算到后面的测试请求头上，会把分配器初始化误读成大块走了堆。
- VMA 的区间长度按页取整，并可能包含内核合并的相邻同权限匿名映射；请求字节数、`malloc_usable_size` 和 VMA 大小不是同一个口径。

本实验不需要 root，不修改内核参数，不触发 OOM。
