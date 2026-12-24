# PB-005：INTx 引脚共享中断与 MSI-X 对照实验（QEMU i440FX）

**对应教程**：https://geek-doc.cn/pcie/beginner/pb-legacy-intx-and-dma-heritage.html（上线后生效）

本实验启动一台一次性 QEMU `pc`（i440FX + PIIX3）客户机：挂两块 `rtl8139` 网卡（`00:03.0`、`00:07.0`，各有自己的 `user` netdev，不接外网），根磁盘是一块 `virtio-blk`（`00:04.0`）。两块 `rtl8139` 只有传统 INTx 引脚、没有 MSI/MSI-X 能力，被 `8139cp` 驱动接管后都路由到同一个 IO-APIC GSI 10，`/proc/interrupts` 里共享成一行；`virtio-blk` 用 MSI-X（3 个向量），配置空间 `Interrupt Disable` 位已置 1，传统 IRQ 11 路由没有对应的 IO-APIC 行，三个 `PCI-MSIX` 向量分别记 `virtio0-config`、`virtio0-req.0`、`virtio0-req.1`。采集全部只读，唯一的写操作是把两块网卡 `ip link set up`，让驱动注册中断处理程序；磁盘是临时 qcow2 overlay，不改基础镜像。

## 环境依赖

- Linux 主机，QEMU 8.2.2 或兼容版本，`qemu-img`、`cloud-localds`、`timeout`、`sha256sum`、`base64`、Python 3。
- 一份 Ubuntu 24.04 noble amd64 cloud image，默认路径 `/opt/guest/noble-server-cloudimg-amd64.img`，可用 `GUEST_IMAGE` 覆盖。
- 客户机内需要 `pciutils`（`lspci`）、`iproute2`（`ip`）与 `8139cp` 内核模块，Ubuntu cloud image 已包含。
- 有 `/dev/kvm` 时使用 KVM，否则自动退回 TCG；本机容器无 `/dev/kvm`，实测走 TCG。

## 运行

```bash
GUEST_IMAGE=/path/to/noble-server-cloudimg-amd64.img bash run.sh
```

可用环境变量：

- `GUEST_IMAGE`：客户机 qcow2 镜像路径。
- `QEMU_BIN`：QEMU 可执行文件，默认 `qemu-system-x86_64`。
- `QEMU_TIMEOUT`：单次启动与采集的超时秒数，默认 1200。
- `RESULTS_DIR`：结果目录，默认脚本旁的 `results/`。
- `KEEP_WORK=1`：保留临时 overlay、ISO 与工作目录，仅调试用。

`run.sh` 生成 overlay 与 cloud-init seed ISO（`guest-collect.sh` 内嵌 `intx_probe.py` 的 base64），启动 QEMU，把客户机第二串口（`/dev/ttyS1`）输出 `tr -d '\r'` 归一化成 `results/guest-serial.log`，再拼成 `results/run1.log`，最后运行 `decode_intx.py` 把逐条断言与摘要追加到日志末尾。

## 拓扑（本次）

```text
00:00.0 i440FX Host bridge（BusMaster-，无中断引脚）
+- 00:01.0 PIIX3 ISA bridge
+- 00:01.1 PIIX3 IDE（BusMaster+，传统 IRQ 14/15）
+- 00:01.3 PIIX4 ACPI（pin A 路由到 IRQ 9，acpi）
+- 00:02.0 VGA 1234:1111（无中断引脚）
+- 00:03.0 rtl8139 10ec:8139（pin A，无能力列表，路由到 IRQ 10）  ens3
+- 00:04.0 virtio-blk 1af4:1001（MSI-X Enable+ Count=3，INTx Disable=1）  根磁盘
\- 00:07.0 rtl8139 10ec:8139（pin A，无能力列表，路由到 IRQ 10）  ens7
```

两块 `rtl8139` 的 `INTA#` 由 PIIX3 的中断路由送到同一个 IO-APIC GSI 10：`/proc/interrupts` 行是 `10: 0 447 IO-APIC 10-fasteoi ens3, ens7`，`/sys/kernel/irq/10` 的 `chip_name` 为 `IO-APIC`、`type` 为 `level`、`actions` 为 `ens3,ens7`。`virtio-blk` 的三个 MSI-X 向量为 IRQ 24/25/26（`PCI-MSIX-0000:00:04.0`，`hwirq` 0/1/2-edge）：24 号 `virtio0-config`、25 号 `virtio0-req.0`（采样时计数 3343，CPU0）、26 号 `virtio0-req.1`（计数 2539，CPU1）。`/proc/interrupts` 里不存在 IRQ 11 的 IO-APIC 行。

## 文件

- `run.sh`：主机侧启动脚本。写 environment/topology、生成 cloud-init ISO、启动 QEMU、收集客户机串口、拼 `run1.log` 并调用解码器。
- `guest-collect.sh`：客户机 cloud-init 采集脚本。绑定并拉起两块 `rtl8139`，采集 `lspci -D -nn` / `lspci -tv`、`/proc/iomem` 中断控制器区间、dmesg 中 IOAPIC/ACPI routing/MSI 行、`/proc/interrupts`、`lspci -D -nnvvv`，再运行 `intx_probe.py` 并检查 IOMMU 是否存在。
- `intx_probe.py`：只读探针。读取每个 PCI 设备的 256 字节配置空间（VID/DID、Command 各位、Interrupt Line/Pin、能力链表），读 `sysfs` 的 `irq` 与驱动名；解析 `/proc/interrupts` 的 IO-APIC / PCI-MSI / PCI-MSIX 行并附 `/sys/kernel/irq/<n>` 属性；列出 `/sys/class/iommu` 与 `/sys/kernel/iommu_groups`。
- `decode_intx.py`：主机侧解码器，核对两块 `rtl8139` 都是 pin A、BusMaster=1、无能力、共享同一个 IO-APIC IRQ 且 actions 覆盖 `ens3`/`ens7`；逐项核对 MSI-X 能力、向量数、`INTx Disable` 位、无 IO-APIC 行；输出 `PB005_SUMMARY` 行与 `RESULT=PASS`。
- `results/environment.txt`、`results/topology.txt`、`results/exit-status.txt`、`results/guest-serial.log`、`results/run1.log`、`results/decoded-summary.txt`：本次运行环境、拓扑说明、退出状态（`qemu_rc=0`、`collection_marker=complete`）、客户机串口原文、合并日志（以 `$ GUEST_IMAGE=... bash run.sh` 开头，末尾附解码摘要）与解码摘要。

重新核对已有记录不需要再次启动虚拟机：

```bash
python3 decode_intx.py results/guest-serial.log
```

## 本次运行观察

环境：QEMU 8.2.2、TCG、客户机 Ubuntu 24.04.5（内核 `6.8.0-147-generic`）、pciutils 3.10.0、Python 3.12.3，采集时间 `2026-12-23T19:03:23Z`。

关键读数：

| 观察项 | 原始日志依据 |
|---|---|
| 两块 `rtl8139` 都是传统 INTx | `PB005_PCI ... id=10ec:8139 ... pin=A sysfs_irq=10 caps=none`，两行均 `busmaster=1`、`cmd=0x0107` |
| 共享 IRQ 10（IO-APIC，level） | `/proc/interrupts` `10: 0 447 IO-APIC 10-fasteoi ens3, ens7`；探针 `irq=10 ... names=2 actions=[ens3, ens7] sysfs_type=level` |
| 配置空间 Interrupt Line 是陈旧值 | 三个有引脚设备的 `int_line` 原始都是 `0x0b`（11），`sysfs_irq` 才是 10/10/11；`lspci` 的 `Interrupt: pin A routed to IRQ 10` 来自 ACPI 路由 |
| MSI-X 三向量接管 `virtio-blk` | `caps=MSIX(ctrl=0x8002,en=1,size=3)`、`intx_disable=1`、`cmd=0x0507`；`lspci` `Capabilities: [98] MSI-X: Enable+ Count=3 Masked-`，`Control: ... DisINTx+` |
| MSI-X 向量与 CPU | `24 PCI-MSIX-0000:00:04.0 0-edge virtio0-config`、`25 ... 1-edge virtio0-req.0`（3343/0）、`26 ... 2-edge virtio0-req.1`（0/2539）；无 IRQ 11 IO-APIC 行 |
| BusMaster 位 | `00:03.0`、`00:07.0`、`00:04.0`、`00:01.1` 的 `busmaster=1`；`00:00.0`、`00:02.0` 为 0 |
| 无硬件 IOMMU | `PB005_IOMMU sysfs_entries=0 iommu_groups=0`；dmesg 无 `DMAR`/`AMD-Vi` 行（`dmar_or_amdv=0`），只有内核通用 iommu 两行 `Default domain type: Translated` 与 `DMA domain TLB invalidation policy: lazy mode` |

`/proc/interrupts` 快照（`cat` 时刻）与后来探针读取之间计数略有增长：IRQ 10 从 447 到 449、向量 25 从 3342 到 3343、向量 26 从 2537 到 2539，说明采集脚本运行期间这三条线都在继续计数。

## 边界

- 本实验只观察 Linux 客户机内的路由结果与计数器，没有抓 PCI 总线波形，也没有读取 MSI-X 表项里的 message address/data 原始值；INTx 引脚到 PIIX3 PIRQ 的具体线名、IO-APIC 红表项内容均未采集。
- 两块 `rtl8139` 的 `INTA#` 在 PIIX3 上共享到同一 GSI 10 是本次 QEMU 机型与槽位（0x3、0x7）的配置结果，不代表任意槽位都会落到同一 IRQ。
- 客户机没有硬件 IOMMU（i440FX 机型、无 DMAR/AMD-Vi），本实验只能说明该客户机内 DMA 走无重映射的物理地址访问，不能外推到带 VT-d/AMD-Vi 的平台。
- MSI-X 向量在各 CPU 上的计数分布只是本次采样的瞬时结果，不代表固定亲和性配置。
