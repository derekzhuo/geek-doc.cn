# xv6 usertests 多核数回归基线

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-usertests-baseline.html

这个实验在固定的 xv6-riscv 源码与容器工具链中，分别以 `CPUS=1`、`CPUS=2`、`CPUS=4` 启动 QEMU，并在 xv6 shell 中运行不带参数的完整 `usertests`。每轮记录测试项、失败或未完成状态、测试阶段耗时、QEMU 墙钟和完整串口输出。

## 固定版本

- 镜像：`geek-eda:xv6`，本次核对的镜像 ID 为 `sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c`。
- 源码：xv6-riscv `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，直接使用镜像内的 `/opt/xv6`。
- 工具：RISC-V GCC 13.2.0、QEMU 8.2.2、GDB 15.1、bc 1.07.1。
- QEMU 配置：`-machine virt -bios none -m 128M -nographic`，virtio-blk 挂载 `fs.img`，仅 `-smp` 随 CPUS 改变。

本目录不包含完整 xv6 源码。没有该镜像时，可从上游 `https://github.com/mit-pdos/xv6-riscv` 获取上述提交，并自行准备匹配的 RISC-V 交叉编译工具链与 QEMU；脚本默认从 `/opt/xv6` 复制参考树，因此使用其他源码位置时需要调整 `run.sh` 的构建容器步骤。

## 运行

依赖 Docker、支持 PTY 的 macOS/Linux 主机以及 Python 3（仅标准库）。

```bash
./run.sh
```

可选环境变量：

```bash
CPUS_LIST="1 2 4" TEST_TIMEOUT=1200 ./run.sh
RESULTS_DIR=results/repeat-1 ./run.sh
IMAGE=geek-eda:xv6 ./run.sh
```

单次测试阶段超过 `TEST_TIMEOUT` 秒会记为 `timeout`，驱动仍保留该轮日志并继续后续 CPUS。已有结果文件时脚本默认拒绝覆盖；复测请使用新的 `RESULTS_DIR`，或明确设置 `OVERWRITE=1`。

默认流程会创建独立 Docker 命名卷，把 `/opt/xv6` 复制到 `/work/xo009-src`，执行 `make clean`、`make`、`make fs.img`，并保存一份未运行过的 `fs.img`。每轮 QEMU 启动前都把这份镜像恢复为 `fs.img`，避免上一轮残留文件影响测试。三轮按顺序执行，不并行启动 QEMU。

## 为什么不是 `make usertests`

该固定版本的顶层 Makefile 只把 `_usertests` 列入 `UPROGS`，没有名为 `usertests` 的 make 目标。实际执行的是：

```bash
make qemu CPUS=1
# 出现 xv6 shell 提示符后，通过串口输入：
usertests
```

`qemu_usertests.py` 只负责等待 shell、发送命令、识别结束标记、计时和退出 QEMU，不修改内核或测试程序。

## 结果口径

- `test_phase_seconds`：主机驱动从发送 `usertests` 到观察到 `ALL TESTS PASSED`、失败或超时标记的时间，包含串口输出处理开销。
- `qemu_wall_seconds`：容器内围绕 `make qemu CPUS=N` 测得的时间，包括启动、完整测试和 QEMU 退出。
- `session_wall_seconds`：主机侧 Docker/PTY 会话时间，额外包含容器启动等开销。
- `tests_ok`：按 `user/usertests.c` 的测试名与 `OK`/`FAILED` 结果逐行归集；内核在某些边界测试中打印的 `usertrap()` 不自动判为失败，仍以该测试最终的 `OK` 或 `FAILED` 为准。

结果文件：

- `results/summary.csv`：三组可机读摘要。
- `results/summary.json`：完整结果、测试名、逐项状态和缺失/额外测试。
- `results/summary.md`：结果表。
- `results/cpusN.log`：完整串口输出、计时标记和驱动结论。
- `results/cpusN.raw.log`：未经注释追加的 PTY 原始字节。
- `results/environment.log`、`results/build.log`：版本与构建记录。
- `results/run1.log`：环境、构建和三组日志的汇总。

这些耗时只描述上述镜像、主机和串行实验条件下的 QEMU/TCG 运行，不是跨机器性能结论；TCG 下增加 vCPU 也不代表真实硬件的多核扩展性。
