# OpenSBI 与 xv6 特权级实验

**对应教程**：https://geek-doc.cn/xv6/intermediate/xv6-opensbi-machine-mode.html

本实验固定 xv6-riscv 提交 `fa2ddcb7ca87a77af579380a6eafd5aff163b44f`，使用 `geek-eda:xv6` 中的 QEMU 8.2.2、GCC 13.2.0 和 GDB 15.1。实验先记录 QEMU 默认加载的 OpenSBI v1.3 启动信息，再把 xv6 做成由 OpenSBI 交接的 S 态载荷，观察 BASE 扩展探测和 TIME 定时器调用的真实 `ecall` 现场。

## 运行

在已安装 Docker 且存在 `geek-eda:xv6` 镜像的机器上执行。镜像、固定 xv6 源码和 `/opt/xv6` 参考树的准备方法见 [xv6 实验环境](https://geek-doc.cn/xv6/beginner/xv6-lab-env-docker-setup.html)。

```bash
./run.sh
```

脚本会检查 `/opt/xv6` 的提交和工作树状态，在 `/tmp` 的副本上应用唯一补丁，然后完成构建、正常启动、GDB 调用跟踪和未修改 ELF 的地址重叠对照。结束时会再次检查上游参考树没有差异。结果写入 `results/`，最后的 `verification.log` 应包含 `ALL 25 CHECKS PASSED`。

正常启动由 `timeout` 主动结束，因此返回码 124 表示观察窗口结束，不是内核 panic。未修改的 xv6 ELF 与 OpenSBI 都位于 `0x80000000`，QEMU 会在启动前报告 ROM 区域重叠；这是地址布局对照，不是 OpenSBI 本身故障。

## 实际结论

本次启动得到以下关键事实：

- OpenSBI v1.3，运行时 SBI 版本 1.0，固件基址 `0x80000000`。
- 交接地址为 `0x80200000`，下一特权级为 S-mode，`a1` 中的设备树地址为 `0x8fe00000`。
- `GET_SBI_SPEC_VERSION` 返回 `0x1000000`，实现 ID 为 `1`，实现版本为 `0x10003`，三次 BASE 调用错误码均为 0。
- TIME、IPI、RFENCE、HSM、SRST、DBCN 六个扩展的探测值均为 1，错误码均为 0。
- 第一次 TIME 调用来自 `timerinit`，后续调用来自 `clockintr`；`a7=0x54494d45`、`a6=0`，与 SBI TIME 扩展的 `set_timer` 对应。
- 修改后的 xv6 进入 shell，`ls` 能读取 `README`。

补丁只用于说明两种启动链的差别：载荷链接到 `0x80200000`，入口使用 OpenSBI 传入的 hart ID，删除 M 态寄存器配置，并把定时器请求改为 SBI 调用。它没有实现设备树解析、HSM 多核启动或完整的 OpenSBI 通用移植；UART 与 virtio 磁盘仍由 xv6 直接访问。

## 文件

| 文件 | 内容 |
|---|---|
| `experiment.sh` / `run.sh` | 容器内实验流程与宿主机入口 |
| `0001-opensbi-smode-boot.patch` | S 态载荷、内存布局和 SBI 调用的最小改动 |
| `sbi-trace.gdb.in` | 在 BASE 与 TIME 的 `ecall` 指令处打印寄存器和调用者 |
| `verify_results.py` | 对版本、扩展探测、启动结果、调用点和地址重叠的 25 项检查 |
| `results/opensbi-xv6-boot.log` | OpenSBI banner、SBI 探测、xv6 shell 与 `ls` 记录 |
| `results/sbi-calls.log` | 真实 `ecall` 的 EID、FID、参数和返回地址 |
| `results/default-bios-overlap.log` | 未修改 xv6 与 OpenSBI 的加载地址重叠错误 |
| `results/source-audit.log` | 上游 xv6 的 SBI 源码引用与 `ecall`/`mret`/`sret` 分布 |
| `results/kernel-symbols.txt` | 本次构建的函数地址和实际断点地址 |
| `results/sbi-disassembly.txt` | `sbi_base` 与 `sbi_set_timer` 的反汇编 |
| `results/opensbi-smode.diff` | 实验实际应用的完整差异 |
