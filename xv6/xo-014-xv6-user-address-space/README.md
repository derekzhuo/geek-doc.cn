# xo-014：xv6 用户地址空间

对应教程：https://geek-doc.cn/xv6/intermediate/xv6-user-address-space.html（教程上线后生效）

本实验在固定版本的 xv6-riscv 上采集 init、sh 和 xo014probe 的用户页表叶子项，观察 ELF 加载边界、guard page、用户栈、TRAPFRAME、TRAMPOLINE，以及 eager sbrk、lazy sbrk、缺页分配和负数收缩。实验结束后恢复原始源码，重新干净构建并运行完整 usertests。

## 环境

- xv6-riscv：`fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- 镜像：`geek-eda:xv6`
- 镜像 ID：`sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`
- QEMU 8.2.2，`riscv64-unknown-elf-gcc` 13.2.0
- QEMU `virt`、128 MiB RAM、`-bios none`、`-nographic`、CPUS=1
- 主机需要 Docker；结果校验使用 Python 3，无第三方 Python 依赖

`run.sh` 默认核对镜像 ID。镜像或工具链发生变化时，应先核对源码和输出差异，再决定是否调整预期值。脚本把 `/opt/xv6` 复制到独立 Docker 卷中修改，不会改写镜像内的参考源码树。

## 运行

在本目录执行：

```bash
RESULTS_DIR=results/local-1 ./run.sh
```

默认依次运行 `trace` 和 `regression`，并在结束后调用 `verify_results.py`。`results/local-1` 不应与随包保存的 `results/repeat-1` 混用；使用新的结果目录可以保留原始记录。

只采集地址空间与 sbrk 轨迹：

```bash
PHASES=trace RESULTS_DIR=results/local-trace ./run.sh
```

只恢复原始源码并运行完整回归：

```bash
PHASES=regression RESULTS_DIR=results/local-regression ./run.sh
```

单独校验结果目录：

```bash
python3 verify_results.py --results results/local-trace
python3 verify_results.py --results results/local-regression
```

如果要在同一个结果目录中重跑，需要显式设置 `OVERWRITE=1`，并确认覆盖的是自己的本地记录。容器内的 QEMU 命令为 `make qemu CPUS=1`；trace 阶段在 shell 中运行 `xo014probe`，regression 阶段运行不带参数的 `usertests`。

## 结果内容

`results/repeat-1/` 保存了一轮完整结果：

- `trace.log`：init、sh、xo014probe 的 PTE 转储，以及三次 sbrk 和两次懒缺页记录。
- `trace.raw.log`：未经终端控制字符清理的串口记录。
- `elf-segments.json`：三个程序的 PT_LOAD 文件大小、内存大小和结束地址。
- `parsed-trace.json`：按事件解析后的虚拟地址、物理地址、PTE 与权限。
- `verified-summary.json`：进程布局、sbrk、缺页和回归结果摘要。
- `usertests-cpus1.log`、`usertests-cpus1.json`：完整回归串口输出和逐项结果。
- `environment.log`、源码哈希、构建日志和测试清单：用于核对工具链与恢复状态。

本轮 xo014probe 的 `sz` 初始为 `0x4000`，ELF 加载段末尾为 `0x1020`，guard 位于 `0x2000` 且 `U=0`，用户栈位于 `0x3000`。eager 增长 12288 字节后 `sz=0x7000`；lazy 增长 8192 字节后 `sz=0x9000`，但访问前没有新增叶子映射。访问 `0x7000` 和 `0x8000` 时分别补入物理页，随后 `sbrk(-20480)` 使 `sz` 回到 `0x4000` 并释放五页。

恢复原始源码后，本轮完整 usertests 为 75/75 OK，0 failed、0 unfinished；测试阶段 478.76 秒，QEMU 墙钟 480.324 秒。该耗时只属于这一轮 QEMU 软件模拟和当时宿主机负载，不是固定基准，也不是某个内存管理函数的开销。

## 限制

PTE 转储是在受限事件点遍历当前进程的有效叶子项，不包含页表页数量和全部物理内存占用。guard page 的结论来自其有效位、物理页和 `PTE_U`，实验没有主动执行栈越界写来观察异常。两次懒缺页只覆盖两个已分配页的实际访问，没有覆盖物理页耗尽、非页对齐收缩、跨 guard 的大步越界或多核并发缺页。

回归使用恢复后的原始内核，不代表插桩构建也执行了完整 usertests。串口打印会改变执行时序，因此这些记录不能用于测量 sbrk、缺页或页表遍历的性能。
