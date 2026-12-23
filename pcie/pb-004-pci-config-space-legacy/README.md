# PB-004：传统 PCI 配置空间访问（CF8/CFC）与桥路由实验

**对应教程**：https://geek-doc.cn/pcie/intermediate/pb-pci-config-space-legacy.html（上线后生效）

本实验在一台一次性 QEMU i440FX 虚拟机中建立两级 PCI-PCI 桥与两个 `edu` 端点，通过 `setpci`（sysfs 配置路径）和直接读写 x86 I/O 端口 `0xCF8`/`0xCFC` 读取配置空间，并用 QEMU 的 `pci_cfg_read` trace 事件对同一时间窗内的访问逐条核对。所有 PCI 配置访问都是只读的，不写任何配置寄存器；仅向 `0xCF8` 地址锁存端口写入目标地址。系统盘使用临时 qcow2 overlay，不改动基础镜像。

## 环境依赖

- Linux 主机，QEMU 8.2.2 或兼容版本，`qemu-img`、`cloud-localds`、`sha256sum`、`truncate`、`timeout`、`gcc`、`base64`、Python 3。
- 一份 Ubuntu 24.04 noble amd64 cloud image，默认路径为 `/opt/guest/noble-server-cloudimg-amd64.img`，可用 `GUEST_IMAGE` 覆盖。
- 客户机内需要 `pciutils`（`lspci`、`setpci`），Ubuntu cloud image 已包含；脚本经 cloud-init 以 root 执行采集。
- 有 `/dev/kvm` 时使用 KVM，否则自动退回 TCG；两种模式拓扑一致，运行时间有差异。
- 直接端口读探针 `cf8_probe.c` 在主机侧用 gcc 编译后嵌入 cloud-init 脚本，客户机无需编译器；客户机内以 root 调用 `iopl(3)` 后执行 `inl`/`outl`。

## 运行

```bash
GUEST_IMAGE=/path/to/noble-server-cloudimg-amd64.img bash run.sh
```

可用环境变量：

- `GUEST_IMAGE`：客户机 qcow2 镜像路径。
- `QEMU_BIN`：QEMU 可执行文件，默认 `qemu-system-x86_64`。
- `QEMU_TIMEOUT`：单次启动与采集的超时秒数，默认 900。
- `RESULTS_DIR`：结果目录，默认脚本旁的 `results/`。
- `KEEP_WORK=1`：保留临时 overlay、ISO 与 trace 工作文件，仅供调试。

虚拟机没有网络，QEMU 启动时创建 QMP unix socket，并以 `-trace file=...` 指定 trace 输出文件；`pci_cfg_read` 事件默认未启用。客户机打印 `PB004_TRACE_REQUEST` 后等待 6 秒，主机侧通过 QMP `trace-event-set-state` 开启事件；客户机完成读取并打印 `PB004_TRACE_END` 后，主机侧关闭事件。这样 trace 文件中只包含采集时间窗内的配置访问。

## 拓扑

```text
00:00.0 i440FX Host bridge，根总线 00
+- 00:02.0 VGA（1234:1111）
+- 00:03.0 pci-bridge，P/S/S = 00/01/02
|  +- 01:02.0 edu A（1234:11e8）
|  \- 01:01.0 pci-bridge，P/S/S = 01/02/02
|     \- 02:01.0 edu B（1234:11e8）
+- 00:04.0 virtio-blk（根磁盘）
\- 00:01.x PIIX3 ISA/IDE、PIIX4 ACPI
```

`pb0` 的 Secondary 为 01、Subordinate 为 02；`pb1` 的 Secondary 为 02、Subordinate 为 02。拓扑由 `lspci -D -nn` 与 `lspci -tv` 输出核对。

## 文件

- `run.sh`：主机侧启动脚本。编译探针、生成 overlay 与 cloud-init ISO、启动 QEMU、等待客户机标记并用 QMP 开关 trace、整理日志、调用解码器。
- `guest-collect.sh`：客户机 cloud-init 采集脚本。收集拓扑、内核配置访问方式、`/proc/ioports`、MCFG 是否存在；在 trace 时间窗内执行 `setpci` 读取和 `/tmp/cf8_probe`。
- `cf8_probe.c`：用户态直接端口探针。`iopl(3)` 后用 `outl`/`inl` 访问 `0xCF8`/`0xCFC`，覆盖根总线设备、两级桥后设备、不存在总线/设备、锁存使能位清零、非双字对齐偏移、不同偏移重新锁存以及 16 位/8 位窄访问。
- `qmp_trace.py`：通过 QMP unix socket 切换 `pci_cfg_read` 事件状态。
- `decode_cf8.py`：把客户机 `PB004_PORT`/`PB004_ACC` 行与 trace 中的 `pci_cfg_read` 行逐条比对，并解码两个桥的 P/S/S。
- `results/environment.txt`：主机、QEMU、qemu-img、gcc、Python 与客户机镜像哈希、加速模式。
- `results/topology.txt`：本次 QEMU 设备拓扑。
- `results/guest-serial.log`：客户机串口采集原文（LF 归一化）。
- `results/qemu-trace.log`：trace 时间窗内的 `pci_cfg_read` 原始行。
- `results/run1.log`：以命令行 `$ GUEST_IMAGE=... bash run.sh` 开头，合并 `guest-serial.log`、`qemu-trace.log` 与解码摘要；同名文件另存于教程站 `public/shots/pb-pci-config-space-legacy/run1.log`。
- `results/decoded-summary.txt`：客户机读值与 trace 事件逐条核对结果。
- `results/qmp-trace-control.txt`：QMP 开关事件的返回状态。
- `results/pb004.boot.log`、`results/exit-status.txt`：第一串口启动日志、QEMU 返回码与采集完成标记。

重新核对已有记录不需要再次启动虚拟机：

```bash
python3 decode_cf8.py results/run1.log
```

## 本次运行观察

本次环境为 QEMU 8.2.2、TCG、客户机 Ubuntu 24.04.5（内核 `6.8.0-147-generic`）、pciutils 3.10.0。客户机内核日志给出 `PCI: Using configuration type 1 for base access`，`/proc/ioports` 中 `0cf8-0cff : PCI conf1`，`/sys/firmware/acpi/tables/MCFG` 不存在。

关键读数：

| 访问对象 | CF8 值 | 读回值 | 说明 |
|---|---|---|---|
| `00:02.0` `0x00` | `0x80001000` | `0x11111234` | 根总线 VGA 的厂商/设备 ID |
| `00:03.0` `0x18` | `0x80001818` | `0x00020100` | 第一级桥 P/S/S = `00/01/02` |
| `01:02.0` `0x00` | `0x80011000` | `0x11e81234` | 第一级桥后 edu A |
| `01:01.0` `0x18` | `0x80010818` | `0x00020201` | 第二级桥 P/S/S = `01/02/02` |
| `02:01.0` `0x00` | `0x80020800` | `0x11e81234` | 两级桥后 edu B |
| `03:00.0` `0x00` | `0x80030000` | `0xFFFFFFFF` | 超出 Subordinate 的总线号 |
| `01:05.0` `0x00` | `0x80012800` | `0xFFFFFFFF` | 总线 01 上不存在的设备号 |
| `01:02.0` `0x00`（bit31=0） | `0x00011000` | `0xFFFFFFFF` | 锁存使能位清零，无配置周期 |
| `01:02.0` `0x00`（偏移请求 `0x01`） | `0x80011001` | `0x0311E812` | QEMU 模型未拒绝非对齐偏移，按字节偏移跨双字读出 |
| `01:02.0` `0x04` | `0x80011004` | `0x00100103` | Command `0x0103`、Status `0x0010` |

窄访问：`00:02.0` 偏移 `0x00` 用 16 位读回 `0x1234`，用 8 位读 `0xCFC` 得 `0x34`、读 `0xCFE` 得 `0x11`。`decode_cf8.py` 将 5 条 `setpci` 读、10 条 `PB004_PORT` 读、3 条 `PB004_ACC` 读中实际产生配置周期的 17 条与 trace 的 17 条 `pci_cfg_read` 逐条比对，全部一致；`bit31=0` 的第 08 次读没有产生 trace 事件。两个目标不存在的读在 trace 中记为设备名 `empty`（`pci_cfg_read empty 03:00.0 @0x0 -> 0xffffffff` 与 `pci_cfg_read empty 01:05.0 @0x0 -> 0xffffffff`）。

## 边界

本次 QEMU 构建的 trace 事件名是 `pci_cfg_read`，每条只包含设备名、BDF、配置寄存器偏移和读回值，没有访问宽度字段，也没有 Type 0/Type 1 周期类型或桥转发事件。trace 能证明目标 BDF 与寄存器偏移、读回值，以及不存在设备被解析为 `empty` 后返回全 1；它不能证明物理层线上发的是 Type 0 还是 Type 1，也不能证明桥按 P/S/S 窗口过滤。实验没有改写桥的 P/S/S 或窗口寄存器。i440FX 客户机没有 MCFG/ECAM，本实验也不包含 ECAM 访问。
