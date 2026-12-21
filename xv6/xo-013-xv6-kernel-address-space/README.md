# xv6 内核地址空间页表采集与回归

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-kernel-address-space.html

本目录提供一个只读的内核页表普查补丁、QEMU 串口采集脚本和结果校验器。补丁在 `proc_mapstacks()` 完成后遍历已有页表，合并虚拟连续、物理连续且权限相同的叶子项，并检查内核栈邻居、CLINT_BASE、TRAPFRAME 与 `satp`。它不增加、删除或修改地址映射。

## 固定环境

- xv6-riscv：`fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- 容器镜像：`geek-eda:xv6`，镜像 ID `sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`
- QEMU：8.2.2
- RISC-V GCC：13.2.0
- QEMU virt，128 MiB RAM，CPUS=1

脚本把 `/opt/xv6` 复制到独立 Docker 卷后修改副本，不直接改镜像中的源码。每次运行前记录受版本管理的 C、H、S、链接脚本和 Makefile 哈希；回归阶段恢复原始 `kernel/vm.c`，用 `cmp` 和整份哈希清单确认后再执行 `make clean`、完整构建和 `make fs.img`。

## 复现

需要可用的 Docker、Python 3 和匹配的 xv6 镜像。在本目录执行：

```bash
RESULTS_DIR=results/local-1 ./run.sh
```

`results/repeat-1` 是随包保存的原始记录。脚本默认拒绝覆盖已有的阶段日志，因此不要直接用它重跑；需要第二次实验时可换另一个新目录：

```bash
RESULTS_DIR=results/repeat-2 ./run.sh
```

只运行页表采集：

```bash
PHASES=trace RESULTS_DIR=results/trace-1 ./run.sh
```

只运行回归时，建议复用采集阶段保留的卷，其中存有原始 `vm.c` 和源码哈希：

```bash
PHASES=regression VOLUME=xo013-kernel-as KEEP_VOLUME=1 \
  RESULTS_DIR=results/regression-check-1 ./run.sh
```

若使用全新卷运行 `PHASES=regression`，脚本也会先从镜像复制源码并生成基线哈希。完整 `usertests` 不带参数，超时默认为 1200 秒，可用 `TEST_TIMEOUT` 调整。`OVERWRITE=1` 只用于明确需要重做同一结果目录的情况；已发布的原始记录不建议改写。

## 校验

```bash
python3 verify_results.py --results results/repeat-1
```

校验器检查：

- `KERNBASE=0x80000000`、`PHYSTOP=0x88000000`、`MAXVA=0x4000000000`；
- `TRAMPOLINE=0x3ffffff000`、`TRAPFRAME=0x3fffffe000`、`NPROC=64`；
- 每个合并区间的 VA/PA 跨度、页数、页对齐和权限位；
- PLIC、UART0、virtio0 的覆盖关系，内核文本与 RAM 的分界；
- trampoline 的高 VA 到 `trampoline_pa`，而非恒等物理地址；
- 64 个 `KSTACK(i)` 的 VA 集合、独立 PA、单页 RW 权限和无效邻居；
- CLINT_BASE、内核 TRAPFRAME 无有效叶子映射；
- `satp` 的 Sv39 模式位与根页表 PA；
- `usertests` 的启动顺序与源码中的 75 项清单一致，且全部 OK。

日志中的数值除 `nproc=64` 和测试数量外通常以十六进制打印。例如 `valid=40` 表示 64 个有效栈，`guard_checks=80` 表示 128 次邻居 PTE 检查；相邻栈之间的空洞会被上下两个槽各检查一次，因此 128 次检查不等于 128 个不同的保护页。

## 结果文件

`results/repeat-1/` 保存本次运行的原始记录：

- `environment.log`：镜像、工具版本和源码提交；
- `trace-build.log`：打补丁后的干净构建；
- `trace.raw.log`：保留终端回车与控制序列的原始串口记录；
- `trace.log`：便于阅读和检索的文本记录；
- `trace.json`：采集命令、阶段耗时和 QEMU 返回码；
- `source-before.sha256`：恢复阶段使用的完整源码哈希清单；
- `regression-build.log`：源码恢复、哈希核对和干净重建记录；
- `usertests-cpus1.raw.log`、`usertests-cpus1.log`：完整测试输出；
- `usertests-cpus1.json`：测试阶段耗时和返回码；
- `test-inventory.txt`：从 `user/usertests.c` 提取的测试顺序；
- `verified-summary.json`：校验器解析出的区间、权限和测试计数。

页表根 PA、`etext`、trampoline PA 和栈 PA 会随构建及分配变化，不应把这些一次性数值当成源码常量。QEMU TCG 下的墙钟只描述本次运行，不代表真实 RISC-V 硬件性能。
