# xv6 内存占用实测：进程数、堆负载与进程上限

对应教程：https://geek-doc.cn/xv6/intermediate/xv6-memory-usage-measurement.html

## 要回答的问题

同一份 xv6 内核，单进程多占几页堆内存、多 fork 几个进程，物理内存真的会按什么斜率被吃掉？128 MiB 内存和 `NPROC=64` 的进程表上限，究竟哪一个先撞墙？

实验用一条只读系统调用 `memstat()` 返回空闲链长度、启动时的初始空闲页数、当前进程数与调用进程已映射的用户页数，再用 `user/memloadtest.c` 分四段采集：单进程堆从 0 增到 32 页、保留 0/1/2/4/8 个常驻子进程、继续 fork 到 `fork()` 返回 -1、最后释放全部子进程核对账本。这份 xv6 的 `sbrk()` 是急切分配，`fork()` 经 `uvmcopy()` 逐页复制物理页，所以每多一个持有 32 页堆的子进程，空闲页数都会可测地下降。

## 固定环境

- xv6-riscv：`fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- Docker 镜像：`geek-eda:xv6`
- 镜像 ID：`sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`
- QEMU 8.2.2，`riscv64-unknown-elf-gcc` 13.2.0
- QEMU `virt`、128 MiB RAM、1 个 CPU、`-nographic`
- 宿主机只需要 Bash、Docker 和 Python 3；校验脚本只使用 Python 标准库

`run.sh` 会核对镜像 ID 与源码提交，把 `/opt/xv6` 复制到独立 Docker volume 中打补丁、构建并运行，结束后删除容器与工作卷；不会改写镜像里的参考源码，也不会改写宿主机上的 xv6 工作树。

## 复现

在公开仓库的 `xv6/xo-020-xv6-memory-usage-measurement/` 目录执行：

```bash
./run.sh
python3 verify_results.py --results results/local-1
```

默认结果写入 `results/local-1`。目标结果已存在时脚本会停止；确认重跑同一目录时显式设置 `OVERWRITE=1`，旧的顶层结果文件会先归档到 `attempts/<时间戳>-<进程号>/`。需要保留工作卷以便检查时设置 `KEEP_VOLUME=1`，也可用 `RESULTS_DIR` 指定新目录。

## 校验口径

`verify_results.py` 不搜索成功关键字，而是按 `kernel/proc.c`、`kernel/vm.c`、`kernel/sysproc.c` 与 Sv39 三级页表结构独立重算物理页账本：

- 启动空闲页数必须等于 `(PHYSTOP - PGROUNDUP(end)) / 4096`，每行 `allocated` 必须等于 `boot_free - free`；
- 单进程堆阶段：`sz` 每档增加 4096×页数，`user_pages` 同步增加，实付物理页不少于新增用户数据页且页表页开销不超过 3 页，空闲页单调不增；
- fork 阶段：按源码推导每个子进程固定消耗 6 页（1 页 trapframe + 5 页三级页表：根页共享，低地址区 1 个 L1 + 1 个 L0，高地址 trampoline/trapframe 区 1 个 L1 + 1 个 L0），再加父进程每个 `PTE_V` 用户页复制出的 1 页数据页，逐档核对 `free` 与 `32502 - 子进程数 × 42` 的精确线性关系及严格单调性；
- 进程上限：`fork()` 失败时 `nproc` 必须达到 `NPROC=64`，子进程数为 `64 - 3 = 61`（init、sh 与测试进程本身占 3 个槽），且剩余空闲页仍超过启动空闲页数的一半；
- 回收阶段：全部子进程退出且管道最后一端关闭后，空闲页回到堆分配完成时的数值，账本闭合。

结构化曲线写入 `memory-curve.json` 与 `memory-curve.csv`，结论写入 `parsed-results.json` 与 `verified-summary.json`。

## 结果文件

- `environment.log`：UTC 日期、系统与 Docker 版本、镜像 ID、工具版本与固定配置
- `source-commit.txt`、`source-before.sha256`：源码提交与补丁前的文件哈希
- `xv6-memstat.patch`：补丁全文；`applied.diff`：容器内的实际生效改动
- `build.log`、`build-hashes.txt`：构建输出与内核、文件系统镜像哈希
- `run1.log`、`run1.raw.log`、`run1.json`：完整串口文本、原始字节流与会话计时
- `memory-curve.json`、`memory-curve.csv`：逐档物理页账本数据
- `parsed-results.json`、`verified-summary.json`：解析结果与校验结论

## 补丁与手工检查

`xv6-memstat.patch` 修改：

- `kernel/syscall.h`、`kernel/syscall.c`：新增系统调用号 23 与分派表项
- `kernel/kalloc.c`、`kernel/defs.h`：记录 `kinit()` 完成后的初始空闲页数 `xo020_boot_free`，提供只读的 `xo020_count_free()`（在 `kmem.lock` 下遍历空闲链计数，不改变分配器行为）
- `kernel/sysproc.c`：实现 `sys_memstat`，向用户缓冲区写回 `end`、`PHYSTOP`、初始空闲页、当前空闲页、进程表占用数与调用进程 `PTE_V` 用户页数
- `user/user.h`、`user/usys.pl`：声明与陷入桩生成规则
- `Makefile`：`UPROGS` 中加入 `_memloadtest`
- `user/memloadtest.c`：四段测试程序（本目录 `user/` 下另存一份源码副本）

在固定提交上可手工应用：

```bash
git apply --check /path/to/xv6-memstat.patch
git apply /path/to/xv6-memstat.patch
make clean && make -j2 && make fs.img && make qemu CPUS=1
```

进入 shell 后运行 `memloadtest`。结束后用 `git restore .` 并删掉未跟踪的 `user/memloadtest.c` 即可恢复；自动化脚本全程使用独立副本，不需要手工恢复。

## 实验边界

`memstat()` 计数只在单 CPU 下作为只读观察使用；它没有修改 `kalloc()`/`kfree()` 的 LIFO 行为，但多核场景下遍历空闲链时持锁时间会随链长增长，不能把这次测量当成生产内核的开销评估。实验固定 128 MiB RAM、`CPUS=1`、32 页用户堆与 `uvmcopy()` 的急切复制路径；换个版本如果启用了写时复制（Copy-on-Write，CoW），每进程增量就不再是 42 页。剩余空闲页超过九成时 `fork()` 就因 `NPROC=64` 失败，因此本实验没有覆盖物理内存耗尽、分配器返回 0 与 OOM（Out Of Memory，内存不足）杀进程路径。
