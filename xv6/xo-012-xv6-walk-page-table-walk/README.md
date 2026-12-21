# xv6 walk 页表遍历实验

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-walk-page-table-walk.html

这个实验在 xv6-riscv 的 `kernel/vm.c` 中加入少量受限打印，观察 `exec` 建立第一个 ELF 页面和随后运行 `ls` 时的 `walk()` 查询。日志包含虚拟地址、三级索引、当前页表、PTE 地址、原始 PTE 值、中间页表分配、叶子写入和直接返回地址。完成观察后恢复原始 `vm.c`，重新构建并运行完整的不带参数 `usertests`。

## 固定环境

- 源码：xv6-riscv `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，使用镜像内 `/opt/xv6`。
- 镜像：`geek-eda:xv6`；本次镜像 ID 为 `sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`。
- 工具：`riscv64-unknown-elf-gcc` 13.2.0、QEMU 8.2.2、GNU Make 4.3。
- 配置：QEMU `virt`、`-bios none`、128 MiB、`-nographic`、`CPUS=1`。

目录不包含完整 xv6 源码。没有上述镜像时，可以从 `https://github.com/mit-pdos/xv6-riscv` 获取固定提交，并准备匹配的 RISC-V 交叉工具链与 QEMU；若参考源码位置不同，需要调整 `run.sh` 中复制 `/opt/xv6` 的步骤。

## 运行

依赖 Docker、macOS/Linux 主机和 Python 3（仅标准库）。

```bash
RESULTS_DIR=results/repeat-1 ./run.sh
```

使用新的结果目录，避免覆盖随包保存的本轮记录。脚本默认依次执行：

1. 创建独立 Docker 命名卷，把 `/opt/xv6` 复制到 `/work/xv6`，保存原始 `vm.c` 和源码哈希清单。
2. 应用 `walk-trace.patch`，构建插桩内核与干净的 `fs.img`。
3. 启动单核 QEMU，等待 shell 后执行 `ls`，保存完整串口记录。
4. 使用 `riscv64-unknown-elf-addr2line` 符号化返回地址。
5. 恢复原始 `vm.c`，核对源码哈希，重新干净构建。
6. 恢复干净磁盘镜像，执行完整 `usertests`，按测试名归集 75 个入口。
7. 校验 PTE 地址与物理地址关系、测试清单和最终结果，生成 `results/summary.json` 与 `results/summary.md`。

脚本不会修改 `/opt/xv6`。默认在结束时删除临时卷；需要分两阶段运行或保留工作树时：

```bash
RESULTS_DIR=results/repeat-1 PHASES=trace VOLUME=xo012-walk KEEP_VOLUME=1 ./run.sh
RESULTS_DIR=results/repeat-1 PHASES=regression VOLUME=xo012-walk KEEP_VOLUME=1 ./run.sh
docker volume rm xo012-walk
```

其他常用变量：

```bash
RESULTS_DIR=results/repeat-1 ./run.sh
TEST_TIMEOUT=1200 BOOT_TIMEOUT=180 ./run.sh
IMAGE=geek-eda:xv6 PLATFORM=linux/amd64 ./run.sh
OVERWRITE=1 ./run.sh
```

已有同名结果日志时默认拒绝覆盖。`TEST_TIMEOUT` 只限制主机串口驱动等待 `usertests` 结束标记的时间，`BOOT_TIMEOUT` 限制等待启动和 shell 的时间；超时后仍会保留串口输出并结束 QEMU。

镜像中没有 `patch` 命令，因此 `apply_unified_patch.py` 按补丁中的上下文应用这个单文件 diff。`walk-trace.patch` 是标准 unified diff，也可以直接审阅或在已有工具链中使用。

## 观测范围

插桩只采集本次单核启动中 PID 3 的少量记录：新 `exec` 页表的前四次 `walk()`，以及提交后名为 `ls` 的前两次 `walk()`；`mappages()` 只额外记录一次 `va=0` 的叶子写入。其他进程和地址不会持续打印。

本次没有删除中间 PTE，也没有注入物理页耗尽。因此日志直接展示有效项命中和中间级分配；`alloc=0` 缺失、`kalloc()` 失败和非法 `va` 的行为需要另外设计故障实验，不能从这份成功日志中声称已经实测。插桩会改变执行时序，不能用来测量 `walk()` 的调用开销。

## 本次记录

限定采集到 6 次完整 `walk()`：`exec` 新页表 4 次、提交后的 `ls` 2 次。`va=0` 的 L2/L1 均发生分配，`mappages()` 随后写入叶子 `0x21fc881b`，`walkaddr()` 以 `alloc=0` 再次查询并命中。恢复未插桩源码后，完整 `usertests` 为 75/75 项 `OK`，失败和未完成均为 0；主机串口观测的测试阶段为 519.071 秒，QEMU 墙钟为 520.524 秒。这些时间只描述本轮 TCG 环境，不是硬件性能结论。

## 结果文件

- `results/trace.log`：完整 `ls` 会话、命令标记、计时和驱动结论。
- `results/trace.json`：会话状态、QEMU 退出码和墙钟。
- `results/callers.log`：直接返回地址对应的函数与插桩源码位置。
- `results/usertests-cpus1.log`：恢复原源码后的完整 `usertests` 输出。
- `results/usertests-cpus1.json`：逐项状态、缺失/额外测试、耗时和退出码。
- `results/test-inventory.txt`：从固定 `user/usertests.c` 提取的测试顺序。
- `results/environment.log`、`results/*build.log`：版本、构建和源码恢复记录。
- `results/source-before.sha256`：恢复后逐项核对的原始源码哈希清单。
- `results/summary.json`、`results/summary.md`：自动校验后的摘要。

`verify_results.py` 检查每次查询的三级索引、PTE 地址、子表物理地址、叶子 PA、`mappages()` 与后续 `walkaddr()` 的叶子值是否一致，并核对完整测试清单。它不会把一次通过扩展成所有并发、内存耗尽或多核路径的证明。
