# MA001 进程地址空间与 malloc 阶段观察

对应教程：https://geek-doc.cn/memory-allocator/fundamentals/ma-process-memory-map.html （教程上线后生效）

这个实验用同一个 Linux 进程观察六个阶段：测试分配前、一次 128 字节分配后、8 MiB 分配但尚未逐页触碰后、逐页触碰后、释放 8 MiB 大块后、释放小分配后。每个阶段保存完整 `/proc/self/maps`、`/proc/self/smaps_rollup`，以及 `/proc/self/status` 中的 VmSize、VmRSS、RssAnon、VmData、VmStk、VmExe 字段。

探针直接通过 `open/read/write` 访问 procfs，避免为读取文件引入额外的 stdio 或动态分配。程序会检查 procfs 字段完整性、代码/栈/分配地址所在映射、两种 RSS 视图在逐页触碰后的增长，以及本次 8 MiB 分配在释放后的虚拟映射变化。`status` 与 `smaps_rollup` 的绝对读数可能存在小幅差异，因此程序不要求二者逐 KB 相等，而是分别比较同一字段的阶段变化。检查结果以 `CHECK` 行输出，任何一项失败都会以非零状态退出。

## 复现

环境要求：Linux、gcc、make；x86-64 或能提供相同 procfs 字段的架构。不同 glibc、内核、容器运行时和架构的地址布局、映射数量、阈值与释放行为可能不同，具体数值只代表运行时环境。

```bash
make
./ma_process_map
```

保留完整日志：

```bash
set -o pipefail
bash run.sh 2>&1 | tee results/run1.log
```

`run.sh` 同时记录日期、内核、发行版、gcc 与 glibc 版本。原始运行结果见 `results/run1.log`。

本实验不修改内核参数，不触发 OOM，也不要求 root。不要把某一次 `free` 后 RSS 是否下降推广成所有尺寸、线程、glibc 版本和内核的必然行为。
