# XO-045 xv6 文件描述符层：struct file 引用计数与 fd 表共享

固定上游提交：`fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
固定镜像：`geek-eda:xv6`（QEMU 8.2.2 / `riscv64-unknown-elf-gcc` 13.2.0）

本实验在 `/opt/xv6` 的临时副本上给 `kernel/file.c`、`kernel/sysfile.c` 挂 10 项只读计数器，新增 24 号系统调用 `SYS_fdstat` 额外读回当前进程 `ofile` 占用数和全局 `ftable` 引用计数总和（共 12 项），再编译用户程序 `fdprobe.c`。四组场景覆盖：`open`+`dup` 共享偏移与分阶段关闭、`fork` 后子进程 `close` 只减引用不释放、坏 fd 的四种系统调用失败、管道 fd 的读写权限与释放。

复现：

```bash
./run.sh
python3 verify_results.py results
```

`run.sh` 记录环境、源码快照、QEMU 串口原始日志 `results/run1.log`、提取的 `results/fdprobe.log` 与恢复校验 `results/restore-check.txt`；临时副本与 `/opt/xv6` 均恢复为干净上游提交。
