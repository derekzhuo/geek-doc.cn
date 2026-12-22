# AER 错误分级与基线寄存器解析实验

**对应教程**：https://geek-doc.cn/pcie/intermediate/pb-aer-taxonomy.html

本实验在 QEMU q35 虚拟机中挂载两个 PCIe Root Port：一个下游接 QEMU `edu` 设备，另一个接 NVMe 控制器。采集程序只读取 PCI 配置空间、能力链表、sysfs AER 计数器、`lspci` 和内核日志，不写配置空间，也不注入错误。

## 本次结果

- 客户机：Ubuntu 24.04.5 LTS，Linux `6.8.0-147-generic`，`lspci`/`setpci` 3.10.0。
- 共枚举 10 个 PCI function；只有 `0000:00:02.0` 和 `0000:00:03.0` 两个 QEMU Root Port 实现 AER Extended Capability，偏移均为 `0x100`，版本为 2。
- `edu` 位于 `0000:01:00.0`，没有 PCIe Capability；NVMe 位于 `0000:02:00.0`，有 PCIe Endpoint Capability，但没有 AER Extended Capability。
- 每个 Root Port 采集 AER 相对偏移 `0x00–0x44` 的 18 个 dword（72 字节），两个端口合计 36 个采集项，均完成 sysfs config 与 `setpci` 对照，差异为 0，不可读项为 0。该窗口不是 AER 能力结构总长度，也不表示所有列出的可选字段都已实现。
- 采集时 Uncorrectable/Correctable Status、Root Status、Header Log 和 sysfs 错误计数均为 0。该结果只描述本次基线，不表示历史上从未发生过错误。

这些寄存器值来自 QEMU 8.2.2 的设备模型，不是真实主板的通用默认值。实验没有制造错误，因此没有捕获错误 TLP、Header Log 内容、AER 中断或恢复过程。

## 复现准备

主机需要：

- `qemu-system-x86_64`、`qemu-img`；
- `debugfs`（通常由 `e2fsprogs` 提供）；
- `sha256sum`（通常由 coreutils 提供，`run.sh` 直接调用这个命令名）；
- Python 3；
- 一份 Ubuntu noble amd64 cloud image，默认路径为 `/opt/guest/noble-server-cloudimg-amd64.img`，可用 `GUEST_IMAGE` 指定。

macOS 可通过 MacPorts 或 Homebrew 安装 coreutils，并让 `gsha256sum` 以 `sha256sum` 命令名出现在 `PATH` 中；也可以把 `run.sh` 里的 `sha256sum` 调用统一替换为 `shasum -a 256`。只重新解析已有日志时不需要哈希工具。

客户机根文件系统需要 `lspci`、`setpci`、Python 3 和 NVMe 模块。本次使用的镜像已经包含这些工具；换用精简镜像前请先确认。没有 `/dev/kvm` 时脚本自动使用 TCG，启动和采集会慢一些。

## 运行

```bash
# 从 cloud image 的 /boot 提取内核与 initrd；已有 .extract 时可跳过
GUEST_IMAGE=/path/to/noble-server-cloudimg-amd64.img ./extract-kernel.sh

# 启动虚拟机、采集并解码；超时默认 900 秒，本次使用 600 秒
GUEST_IMAGE=/path/to/noble-server-cloudimg-amd64.img \
QEMU_TIMEOUT=600 \
./run.sh
```

也可以通过 `KERNEL_IMAGE` 和 `INITRD_IMAGE` 指定已经提取的文件，通过 `RESULTS_DIR` 改变结果目录。虚拟机无网络，使用临时 qcow2 overlay 和 64 MiB NVMe 镜像，采集结束后自动关机；临时文件默认清理。

只重新解析已有日志：

```bash
python3 decode_aer.py \
  --guest-log results/guest.log \
  --output results/decoded-aer.txt
```

解码程序只读取日志，不访问 PCI 设备，也不调用 `setpci`。位定义对照 Linux 6.8 UAPI `include/uapi/linux/pci_regs.h`，`lspci` 字段显示范围对照 pciutils 3.10.0 的 `ls-ecaps.c`。

## 文件

| 文件 | 作用 |
|---|---|
| `run.sh` | 创建临时虚拟磁盘并启动 q35/QEMU |
| `extract-kernel.sh` | 从 cloud image 提取引导所需内核与 initrd |
| `make_initrd.py` | 把采集脚本和 init-bottom 钩子追加进 initrd |
| `param.conf` | initrd 钩子：挂载必要文件系统并运行采集 |
| `guest-collect.sh` | 采集 `lspci`、中断、dmesg、sysfs 与配置空间 |
| `aer_probe.py` | 遍历标准/扩展能力并逐 dword 对照 `setpci` |
| `decode_aer.py` | 解析原始日志，输出状态、掩码、严重度和根端口寄存器 |
| `results/guest.log` | 客户机完整串口采集记录 |
| `results/decoded-aer.txt` | 逐位解码结果 |
| `results/environment.txt` | 本次主机、QEMU、镜像和工具版本 |
| `results/topology-args.txt` | 虚拟机拓扑与设备参数 |
| `results/boot.log`、`results/exit-status.txt` | 引导和结束状态 |

`.extract/`、`__pycache__/`、`*.pyc`、临时磁盘镜像和运行时 PID 文件均已由本目录的 `.gitignore` 排除，不入库；内核、initrd 和临时镜像仍保留在本地供复跑，可由上述脚本重新生成。
