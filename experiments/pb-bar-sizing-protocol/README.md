# PCIe BAR 容量探测：写全 1、读回掩码与恢复

**对应教程**：https://geek-doc.cn/pcie/intermediate/pb-bar-sizing-protocol.html

本实验在一次性 QEMU 虚拟机中对 `edu` 和 QEMU NVMe 控制器执行 BAR sizing：保存 Command 与 BAR 原值，临时清除 I/O/Memory 解码位，向 BAR 地址字段写 `0xFFFFFFFF`，读回后解码类型、预取属性、地址宽度和窗口大小，再恢复原值与 Command。`edu` 恢复后通过 `resource0` 读取 ID、写 Liveness 并检查按位取反结果，确认 MMIO 路径仍然可用。

主机侧 `decode_bar.py` 还提供 32 位 Memory、Prefetchable Memory、64 位 Memory、I/O 和未实现 BAR 的编码向量。模拟向量用于验证编解码函数，不冒充本次设备实测值；真实设备结果只来自 `results/guest.log`。

## 本次结果

2026-12-22 的运行中，edu 位于 `0000:01:00.0`，BAR0 原值为 `0xfe800000`，sizing 读回 `0xfff00000`，解码为 32 位、非预取、1 MiB；NVMe 位于 `0000:02:00.0`，BAR0 原低/高 dword 为 `0xfe600004`/`0x00000000`，读回为 `0xffffc004`/`0xffffffff`，解码为 64 位、非预取、16 KiB。两者的 Command 均按 `0x0103 → 0x0100 → 0x0103` 变化，BAR 两个 dword 均恢复并逐值核对成功。

edu 的 `resource0` 在探测前后都能读到 ID `0x010000ed`；恢复后写入 `0x12345678` 仍读回 `0xedcba987`。sysfs `resource`、`lspci [size=...]` 与 `/proc/iomem` 的区间一致：edu 为 `0xfe800000–0xfe8fffff`，NVMe 为 `0xfe600000–0xfe603fff`。NVMe 驱动解绑和重新绑定均成功，但本次没有运行 NVMe 读写或文件系统测试。

## 环境

- QEMU 8.2.2、`qemu-img`；从 cloud image 提取内核时还需要 `debugfs`
- Ubuntu noble amd64 cloud image；客户机使用 `lspci`、`setpci`、`/proc/iomem`、sysfs 和 Python 3
- 主机侧 Python 3，仅使用标准库
- 无 `/dev/kvm` 时自动使用 TCG；本次实验没有 KVM，也没有真实 PCIe 链路抓包
- q35 机器、单 vCPU、1024 MiB 内存，两个 `pcie-root-port` 分别挂载 `edu`（`1234:11e8`）和 NVMe（`1b36:0010`）

基础镜像不会被修改。`run.sh` 创建临时 qcow2 overlay 和 64 MiB NVMe 原始镜像，直接引导从镜像提取的内核与 initrd；注入 initrd 的采集钩子在根文件系统挂载后运行，不进入完整 systemd 或 cloud-init。客户机采集结束后自动关机并清理临时文件。TCG 下启动可能较慢，建议留出至少 900 秒。

## 复现

先从 cloud image 的 `/boot` 分区提取内核与 initrd（已提取且设置 `KERNEL_IMAGE`、`INITRD_IMAGE` 时可跳过），再启动虚拟机：

```bash
GUEST_IMAGE=/path/to/noble-server-cloudimg-amd64.img ./extract-kernel.sh
GUEST_IMAGE=/path/to/noble-server-cloudimg-amd64.img QEMU_TIMEOUT=900 ./run.sh
```

本次在 `geek-eda:pcie` 镜像内执行时，`GUEST_IMAGE` 默认为 `/opt/guest/noble-server-cloudimg-amd64.img`。也可以在装有上述依赖的 Linux 主机直接运行。`.extract/` 只放可重新生成的内核和 initrd，不提交二进制文件。

虚拟机直接引导提取出的内核与 initrd。`make_initrd.py` 把采集脚本和 `param.conf` 插入 initrd 第一个 cpio 段，`param.conf` 等根文件系统可执行后再进入 chroot 采集，因此不依赖 cloud-init 或完整 systemd 的启动顺序。根文件系统位于临时 qcow2 overlay，采集期间重新挂载为可写，结束后随临时目录清理。

单独重新解析已有日志：

```bash
python3 decode_bar.py --guest-log results/guest.log \
  --output results/decoded-bars.txt
```

脚本要求至少一个 BAR 恢复成功且 `edu` 的恢复后 MMIO 检查通过。NVMe 若已有驱动，会先解绑；结束后尝试重新绑定。不要把这个流程直接搬到正在使用的物理设备上：临时关闭 Memory/I/O 解码会中断设备访问，驱动仍在使用 BAR 时可能导致超时、复位或数据损坏。

## 文件

- `extract-kernel.sh`：从 cloud image 的 `/boot` 分区提取匹配的内核和 initrd 到 `.extract/`。
- `run.sh`：创建一次性虚拟机，在配置访问窗口内启用 QEMU trace，并检查采集完成标记。
- `make_initrd.py`、`param.conf`：把采集脚本和延迟执行钩子插入 initrd，等根文件系统就绪后运行。
- `guest-collect.sh`：采集 `lspci -vvv`、配置空间、sysfs `resource`、`/proc/iomem`，执行保存、写全 1、读回、恢复和 MMIO 复核。
- `decode_bar.py`：模拟 sizing 编码/解码，并对照真实日志中的 BAR 原值、读回值、资源区间、`lspci [size=...]` 和 iomem 标签。
- `results/guest.log`：客户机完整原始输出。
- `results/boot.log`：客户机启动控制台。
- `results/config.trace`：QEMU 设备模型的配置读写与映射更新事件。
- `results/decoded-bars.txt`：模拟向量和真实 BAR 解码结果。
- `results/environment.txt`、`results/topology-args.txt`：版本、加速器和设备拓扑。

## 判读口径

Memory BAR 使用低 dword 的 bit 0 判断空间类型，bit[2:1] 表示地址宽度，bit 3 是 Prefetchable 属性，地址位使用 bit[31:4]。I/O BAR 的地址位使用 bit[31:2]。64 位 Memory BAR 占用相邻两个 32 位寄存器，高 dword 必须与低 dword 一起保存、写全 1、读回和恢复。

对合法的 2 的幂译码窗口，读回值中最低的已实现地址置位决定窗口大小；也可以对地址掩码按位取反后加 1。原始 BAR 的低位是基址与类型标志，不能直接拿原值计算容量。`/proc/iomem` 和 sysfs `resource` 是内核资源视图，临时改写配置空间不会让内核自动重建资源树，因此它们用于对照已分配区间，而不是 sizing 瞬间的实时镜像。

字段定义可核对 Linux 6.1.8 的 `include/uapi/linux/pci_regs.h`：`PCI_COMMAND_IO`、`PCI_COMMAND_MEMORY`、`PCI_BASE_ADDRESS_MEM_TYPE_64`、`PCI_BASE_ADDRESS_MEM_MASK` 和 `PCI_BASE_ADDRESS_IO_MASK`。`drivers/pci/probe.c` 中的 `decode_bar()`、`pci_size()` 和 `__pci_read_base()` 给出了内核保存原值、关闭解码、写全 1、处理 64 位高 dword 和恢复 Command 的具体流程。

## 边界

本实验验证的是 QEMU 设备模型与 Linux 客户机配置/资源接口。QEMU 的 `pci_cfg_read`、`pci_cfg_write` 和映射更新事件不是物理链路上的 PCIe TLP 抓包，不能据此推断真实主板的电气行为、链路时序、寄存器容错或所有设备的 sizing 实现。真实设备还可能有非标准 BAR、虚拟功能 BAR、ROM BAR、大于 4 GiB 的窗口以及平台固件分配差异，需要结合设备手册和具体内核版本分析。
