# brk、sbrk 与 malloc 的程序边界观察

对应教程：https://geek-doc.cn/memory-allocator/fundamentals/ma-brk-sbrk-program-break.html （教程上线后生效）

这个实验在 Linux 进程中读取 `sbrk(0)`，同时用原始 `brk(0)` 系统调用交叉核对，并解析 `/proc/self/maps` 判断待测指针位于 `[heap]`、匿名映射还是其他映射。

包含三组场景：

1. `direct`：只在独立进程中执行一次 `sbrk(4096)` 和一次 `sbrk(-4096)`，验证返回的旧边界及边界增减。该进程不混用 `malloc`。
2. `small`：连续申请 64 个 64 字节块，记录每次申请后的边界；随后依次观察第一次普通 `free`、同尺寸再次申请、第二次普通 `free` 和 `malloc_trim(0)`。
3. `probe`：每个尺寸使用一个全新进程。先申请并保留 96 KiB 占位块，再申请待测大块，避免原有堆顶空闲空间刚好满足请求；记录分配、释放和 `malloc_trim(0)` 后的边界，并检查待测地址在释放后是否仍有映射。

`prime_delta` 是占位块引起的边界变化，`break_delta` 是占位之后待测分配引起的变化，两者不能混为一谈。`free_delta` 和 `trim_delta` 分别相对前一个阶段计算。每个尺寸都是独立进程，且待测分配前没有释放过大块 mmap，以减少动态 mmap 阈值的历史影响；这不是禁用动态阈值。

## 复现

需要 Linux、glibc、gcc、make 和 bash。代码使用 Linux 的 `brk` 系统调用号与 procfs，不能直接在 macOS 上运行。不同 glibc、内核、架构、容器运行时和分配历史可能得到不同的扩展批量、阈值及释放结果。

```bash
make
make run
```

保留完整日志：

```bash
set -o pipefail
bash run.sh 2>&1 | tee results/run1.log
```

本次记录的环境为 Ubuntu 24.04.5、gcc 13.3.0、glibc 2.39、x86-64、4 KiB 页。完整输出见 `results/run1.log`。

程序不需要 root，不修改内核参数，也不访问其他进程。非零 `sbrk` 只用于 `direct` 子进程；不要在仍需使用 glibc 堆的进程中自行移动 program break。`make clean` 只删除本目录编译出的 `ma_brk_probe`。
