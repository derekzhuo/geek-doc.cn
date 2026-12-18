# xv6 main 初始化顺序实验

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-kernel-main-init-order.html

本实验固定 xv6-riscv 提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，使用 `geek-eda:xv6` 中的 QEMU 8.2.2、GCC 13.2.0 和 GDB 15.1。实验先记录未修改内核的初始化调用顺序并正常启动，再把 `kvminit()` 移到 `kinit()` 之前，观察第一次建立内核页表时的真实失败路径。

## 运行

在已安装 Docker 且存在 `geek-eda:xv6` 镜像的机器上执行。镜像、固定 xv6 源码和 `/opt/xv6` 参考树的准备与版本核对见 [xv6 实验环境](https://geek-doc.cn/xv6/beginner/xv6-lab-env-docker-setup.html)。

```bash
./run.sh
```

脚本把 `/opt/xv6` 复制到临时目录，检查固定提交和工作树状态，然后完成干净构建、GDB 调用跟踪、正常启动和顺序调换实验。上游 `/opt/xv6` 不会被修改；结束时会再次检查其差异。所有结果写入 `results/`，最后的 `verification.log` 应包含 `ALL 12 CHECKS PASSED`。

正常启动和失败启动都由 `timeout` 主动结束，因此返回码 124 表示观察窗口结束，不是测试脚本异常。脚本只把以下情况判为通过：基线进入 shell 并能列出 `README`；调换后的内核不进入 shell；空分配、异常类型、故障地址和 `memset` 符号均与记录一致。

## 实际结论

未修改的单核启动中，GDB 记录的顺序为：

```text
consoleinit → printkinit → kinit → kvminit → kvminithart
→ procinit → trapinit → trapinithart → plicinit → plicinithart
→ binit → iinit → fileinit → virtio_disk_init → userinit → scheduler
```

把 `kvminit()` 提前到 `kinit()` 之前后，串口只输出 `xv6 kernel is booting`，不会出现 `panic`。此时 `kmem.freelist` 为空，`kvmmake()` 的第一次 `kalloc()` 返回空指针；对该指针执行 `memset` 时发生存储访问异常，`tval=0`。由于 `trapinithart()` 尚未执行，`stvec=0`，随后 CPU 反复从地址 0 取指，因此没有可用的内核异常处理和 panic 输出。

这个结果只证明当前版本中 `kinit()` 对 `kvminit()` 首次页表分配的前置作用，不表示 `main()` 的每一对相邻函数都存在同样强度的直接依赖。

## 文件

| 文件 | 内容 |
|---|---|
| `experiment.sh` / `run.sh` | 容器内实验流程与宿主机入口 |
| `init-order.gdb` | 未修改内核的初始化函数调用跟踪 |
| `failure-state.gdb` | 第一次 `kalloc()` 后、`memset` 前的状态 |
| `0001-move-kvminit-before-kinit.patch` | 唯一的顺序改动，仅交换 `kinit()` 与 `kvminit()` 的先后 |
| `verify_results.py` | 对提交、启动结果、调用顺序和异常证据的 12 项检查 |
| `results/baseline-boot.log` | 基线启动、shell 与 `ls README` 记录 |
| `results/init-order.log` | 真实 GDB 调用顺序 |
| `results/failure-boot.log` | 顺序调换后的串口输出 |
| `results/failure-state.log` | 空分配、`stvec` 和 `satp` 的现场 |
| `results/failure-qemu-int-excerpt.log` | QEMU 异常日志前三行原文 |
| `results/failure-fault-address.log` | 首个异常 PC 的 `addr2line` 结果 |
| `results/dependency-source.txt` | `main.c`、`vm.c`、`kalloc.c` 与 `proc.c` 的相关源码 |
| `results/reordered-main.diff` | 实验实际应用的最小差异 |

QEMU 的完整异常跟踪在失败循环中会迅速增长，脚本只保留前三行和最后一行，并在 `failure-int-count.txt` 记录本次完整日志行数；完整临时文件在提取后删除。
