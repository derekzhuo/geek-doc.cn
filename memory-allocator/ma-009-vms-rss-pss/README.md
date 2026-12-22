# VmSize、RSS、PSS 与 malloc 存活字节实验

**对应教程**：https://geek-doc.cn/memory-allocator/measurement/ma-vms-rss-pss-heap-metrics.html（上线后生效）

这个实验建立两块各 8 MiB 的目标映射：一块由 `memfd_create` 和 `MAP_SHARED` 支持，另一块是 `MAP_PRIVATE | MAP_ANONYMOUS`。父进程逐页触碰后 `fork` 两个子进程，通过管道同步执行共享区只读遍历和私有区写时复制（COW），再依次观察一个子进程退出、父进程解除共享映射、全部测试映射解除时的变化。

实验同时读取：

- `/proc/<pid>/status` 的 `VmSize`、`VmRSS`；
- `/proc/<pid>/smaps_rollup` 的进程级 `Rss`、`Pss`、`AnonHugePages`；
- `/proc/<pid>/smaps` 中目标 VMA 的 `Rss`、`Pss`、`Private_Dirty`、`Shared_Dirty`、`Anonymous`、`AnonHugePages`。

目标 VMA 前后各有一页 `PROT_NONE` 保护页，程序还会核对 VMA 的起止地址，避免把相邻映射或其他同名区域统计进来。两块区域都调用了 `MADV_NOHUGEPAGE`，本次运行使用 4 KiB 基础页，`AnonHugePages` 为 0。

## 文件

- `ma_vms_rss_pss.c`：映射、进程同步、`/proc` 解析与一致性检查。
- `run.sh`：记录系统和工具版本，编译并运行程序。
- `Makefile`：构建入口。
- `results/run1.log`：一次完整运行的原始输出，包含每个阶段的进程级和 VMA 级数据。

## 复现

需要 Linux、C11 编译器、GNU Make 和 Bash。程序使用 `memfd_create`、`/proc` 与 `fork`，不能直接在 macOS 上运行。

```bash
make
bash run.sh
```

也可以在 Ubuntu 24.04 容器中运行。将当前目录挂载为 `/work` 后执行：

```bash
apt-get update
apt-get install -y --no-install-recommends build-essential
bash run.sh
```

程序正常结束时输出：

```text
SUMMARY checks=46 failures=0
ALL_VMS_RSS_PSS_CHECKS_PASSED
```

检查项包括映射大小、目标 VMA 地址、触碰后的 RSS/PSS、COW 后的私有页、进程退出后的 PSS 变化、`munmap` 后的 VMA 是否消失，以及一个无关的 96 字节 `malloc` 对象是否仍然可读。

## 阶段

| 阶段 | 动作 |
|---|---|
| `1_baseline` | 建立测试映射前读取父进程基线。 |
| `2_mapped_untouched` | 两块区域及保护页已建立，但尚未触碰目标页。 |
| `3_parent_touched` | 父进程逐页写共享区和私有区。 |
| `4_fork_before_shared_read` | `fork` 两个子进程，尚未让子进程遍历共享区。 |
| `5_children_read_shared` | 两个子进程只读遍历共享区，尚未写私有区。 |
| `6_children_cow` | 两个子进程逐页写自己的私有区，完成 COW。 |
| `7_one_child_exited` | 一个子进程退出并由父进程 `waitpid` 回收。 |
| `8_parent_detaches_shared` | 父进程 `munmap` 共享区，另一个子进程仍存活。 |
| `9_all_test_mappings_released` | 剩余子进程退出，父进程解除全部测试映射和保护页。 |

## 输出字段

`PROC` 行是进程级数据：

```text
PROC stage=<阶段> slot=<parent|child1|child2> pid=<pid> \
  vmsize_kb=<KiB> vmrss_kb=<KiB> rollup_rss_kb=<KiB> \
  rollup_pss_kb=<KiB> rollup_anon_huge_kb=<KiB>
```

`OBS` 行是两块目标 VMA 的紧凑数据，单位为 KiB：

```text
OBS stage=<阶段> slot=<角色> s_rss=<共享区 RSS> s_pss=<共享区 PSS> \
  p_rss=<私有区 RSS> p_pss=<私有区 PSS>
```

`-1` 表示该进程中已经找不到对应目标 VMA，不表示 RSS 或 PSS 为负数。

`VMA` 行保留目标区域的完整关键字段。其中 `mappers=3` 等数字是实验控制的参与进程数，用于核对阶段，不是从每个物理页的 `mapcount` 逐项读取的精确值。`found=0` 表示目标 VMA 已不存在。

`SUM` 行把当前存活进程的目标 VMA PSS 相加；`DELTA` 行比较释放阶段的进程级差值。

## 读结果时的边界

- RSS 在每个进程中完整计入共享页；PSS 把共享页按映射者数量分摊。
- `Private_Dirty`、`Shared_Dirty` 描述当前页的映射和脏页状态，不等于创建映射时的 `MAP_PRIVATE`、`MAP_SHARED` 标志。只有一个映射者时，`MAP_SHARED` 页也可能显示为 `Private_Dirty`；`fork` 后尚未 COW 的私有页也可能显示为 `Shared_Dirty`。
- PSS 以 KiB 输出，内核分摊和取整会带来小幅差异。三个进程共享 8 MiB 区域时，某次输出的 PSS 总和可能是 8190 KiB，而不是严格的 8192 KiB。
- 在本次 Linux 6.5 容器环境中，`fork` 后子进程已经继承共享 VMA，但读取前目标共享 VMA 的 RSS/PSS 可以为 0；子进程逐页只读遍历后才达到完整 RSS。这个现象只代表本次内核、文件映射和运行环境，不应推广为所有 Linux 上 `fork` 的固定行为。
- `munmap` 只解除当前进程的映射。其他进程仍映射同一物理页时，页面不会立即消失，存活进程的 PSS 还可能因分摊者减少而上升。
- VmSize、RSS、PSS 都不是 `malloc` 存活字节数，也不能单独证明内存泄漏。程序最后保留的 96 字节堆对象在测试映射解除后仍然存在，其 `malloc_usable_size` 为 104 字节。

## 本次验证环境

Ubuntu 24.04.5 LTS、gcc 13.3.0、glibc 2.39、x86_64、Linux 6.5.11 容器，4 KiB 页。完整版本信息和逐阶段数值见 `results/run1.log`。不同内核、体系结构、透明巨页配置和内存压力下，RSS 的即时变化及取整细节可能不同。
