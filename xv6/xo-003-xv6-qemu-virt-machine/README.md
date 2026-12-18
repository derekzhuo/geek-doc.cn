# XO-003：QEMU virt 与 xv6 地址映射实验

**对应教程**：https://geek-doc.cn/xv6/beginner/xv6-qemu-virt-machine.html

导出 QEMU `virt` 机器的设备树与内存树，对照 xv6-riscv 的设备常量、内核链接地址和页表映射，最后启动 xv6 并读取磁盘文件。

## 环境

- macOS 或 Linux 主机，已安装 Docker 与 `dtc`
- 镜像：`geek-eda:xv6`
- xv6-riscv：`fa2ddcb7ca87a77af579380a6eafd5aff163b44f`
- QEMU 8.2.2、`riscv64-unknown-elf-gcc` 13.2.0

镜像可按 [`xv6/xo-001-xv6-lab-env-docker-setup/`](../xo-001-xv6-lab-env-docker-setup) 构建。若使用已有镜像，请确认其中的 xv6 版本与上述提交一致；不同 QEMU、xv6 版本的地址和符号可能变化。

## 运行

```bash
./run.sh
```

脚本会把结果写入 `results/`。容器内只执行导出、编译和启动，不修改 `/opt/xv6` 原目录。启动日志出现 shell 与 `README` 文件项后，QEMU 会由 `timeout` 主动结束，包装器返回 `124` 属于预期行为。

单独执行地址与符号断言：

```bash
python3 verify_map.py \
  results/virt-128m.dts \
  results/info-mtree.log \
  results/kernel-symbols.txt
```

本次实测末行：

```text
ALL 20 CHECKS PASSED
```

## 主要结果

- UART0：`0x10000000`，中断 10；DTB 寄存器长度 `0x100`，QEMU 当前串口 I/O 区为 8 字节。
- virtio-mmio：首槽 `0x10001000`，中断 1；DTB 寄存器长度 `0x1000`。
- PLIC：`0x0c000000`，DTB 与 QEMU 内存树覆盖 `0x600000`；xv6 页表为其预留 `0x4000000` 的映射长度。两者不是同一个量。
- CLINT/ACLINT：从 `0x02000000` 开始；当前 xv6 的 `timerinit()` 使用 `stimecmp`，不要仅凭 `memlayout.h` 中的保留宏推断它仍访问 CLINT。
- RAM：从 `0x80000000` 开始，`-m 64M/128M/256M` 分别对应 `0x4000000/0x8000000/0x10000000` 的 DTB 内存长度。
- 本次构建的 `_entry` 为 `0x80000000`；`etext` 与 `end` 是本次链接结果，不是跨版本常量。

`results/*.dtb` 是可重新生成的设备树二进制，已在本目录 `.gitignore` 中忽略；仓库保留反编译后的 DTS 和文本日志。
