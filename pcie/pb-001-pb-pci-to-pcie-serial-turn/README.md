# PB-001：从传统 PCI 桥到 PCIe 根端口

**对应教程**：https://geek-doc.cn/pcie/beginner/pb-pci-to-pcie-serial-turn.html

这个实验用两个一次性 QEMU 虚拟机观察 PCI 与 PCIe 的枚举拓扑。两台虚拟机都加入两个 QEMU `edu` 设备：第一台把它们挂在同一个 `pci-bridge` 的次级总线上，第二台分别挂在两个 `pcie-root-port` 下。客户机通过第二个串口输出完整的 `lspci` 结果，不配置登录账号、密码、SSH 密钥或网络接口。

## 复现环境

- Linux 主机，或带有 Linux 容器的 macOS / Windows 环境；QEMU 可以使用 KVM，没有 `/dev/kvm` 时脚本自动退回 TCG。
- `qemu-system-x86_64`、`qemu-img`、`cloud-localds`、`timeout`、`sha256sum`。
- 一份 Ubuntu 24.04 noble amd64 cloud image（qcow2）。本实验使用的镜像 SHA-256 为 `04e8f2461a16a44e78a370284471f29616cdd9baf1893df25807b71f985b6c94`；镜像文件不随代码提交。

在 Ubuntu 主机上，脚本依赖可由 `qemu-system-x86`、`qemu-utils`、`cloud-image-utils` 和 `coreutils` 提供。`lspci` 在客户机内执行，因此客户机镜像需要安装 `pciutils`；本次使用的镜像已经包含它，使用其他 cloud image 时请确认。

## 运行

```bash
export GUEST_IMAGE=/path/to/noble-server-cloudimg-amd64.img
./run.sh
```

默认结果写入 `results/`。如果 TCG 启动较慢，可以增大单台虚拟机的时限：

```bash
QEMU_TIMEOUT=900 ./run.sh
```

脚本会为每台机器创建临时 qcow2 overlay 和 NoCloud 初始化 ISO，结束后删除。基础镜像保持不变，也不需要 root 权限；只有 KVM 设备权限需要当前用户可访问。设置 `KEEP_WORK=1` 可以保留临时 overlay 以便排查。

## 输出文件

- `results/environment.txt`：QEMU、qemu-img、客户机镜像摘要、加速方式和时限。镜像只记录文件名与 SHA-256，不保留宿主机上的完整存放路径。
- `results/exit-status.txt`：两台 QEMU 的真实退出码。
- `results/legacy-pci.guest.log`：i440FX/PIIX 与传统 PCI 桥配置的完整客户机输出，包括 `lspci -D -nn`、`lspci -tv`、`lspci -D -nnvv` 和 PCI sysfs 摘要。
- `results/pcie-root.guest.log`：Q35/ICH9 与两个 PCIe 根端口配置的同类输出。
- `results/qemu-device-help.txt`：本次 QEMU 的机型别名和桥设备属性摘录。
- `results/*.boot.log`：本地串口启动日志，已在 `.gitignore` 中忽略；排查启动问题时保留在本机即可。

## 本次观察

本次软件环境为 QEMU 8.2.2、pciutils 3.10.0、Ubuntu 24.04.5 客户机和 Linux `6.8.0-147-generic`，QEMU 使用 TCG。传统 PCI 配置中，桥位于 `00:03.0`，两个端点为 `01:01.0` 和 `01:02.0`；PCIe 配置中，两个根端口位于 `00:02.0`、`00:03.0`，其下游端点分别位于 bus `01` 和 bus `02`。准确地址和桥窗口以各自的原始日志为准。

这些结果只说明 QEMU 提供的配置空间与 Linux 枚举行为。它们不是真实 PCI 插槽的电气测量，也不是 PCIe 链路速率、信号完整性、带宽或延迟测试。QEMU 的端口速度和宽度属性同样不能替代真实硬件的 `LnkCap`、`LnkSta` 与协议分析仪测量。
