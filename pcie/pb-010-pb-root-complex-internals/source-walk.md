# QEMU 8.2.2 gpex host bridge 源码走读索引

源码来源：`https://download.qemu.org/qemu-8.2.2.tar.xz`（QEMU emulator version 8.2.2，Debian `1:8.2.2+ds-0ubuntu1.20`）。行号均对应 `qemu-8.2.2/` 根目录。

## 一、配置入口（ECAM / root device）

| 位置 | 符号 | 作用 |
|---|---|---|
| `include/hw/pci-host/gpex.h:30-35` | `TYPE_GPEX_HOST` / `GPEXHost` | host bridge 对象类型，内含 `PCIExpressHost parent_obj` 与 `GPEXRootState gpex_root` |
| `include/hw/pci-host/gpex.h:37-45` | `GPEXRootState` / `GPEX_NUM_IRQS 4` | PCI 侧根设备状态；4 条 INTx→GSI 路由槽 |
| `include/hw/pci-host/gpex.h:47-64` | `struct GPEXHost` | `io_ioport`/`io_mmio` 与 `_window` 四个 MemoryRegion、`irq[]`/`irq_num[]`、`allow_unmapped_accesses` |
| `hw/pci-host/gpex.c:204-221` | `gpex_root_class_init` | 根设备作为 `00:00.0` 注册：`vendor_id=REDHAT`、`device_id=REDHAT_PCIE_HOST`、`class_id=PCI_CLASS_BRIDGE_HOST`、`user_creatable=false` |
| `hw/pci-host/gpex.c:172-180` | `gpex_host_initfn` | 实例化子对象 `gpex_root`，固定 `addr=PCI_DEVFN(0,0)`、`multifunction=false` |
| `hw/pci-host/gpex.c:85-86` | `gpex_host_realize` → `pcie_host_mmcfg_init(pex, PCIE_MMCFG_SIZE_MAX)` | 初始化 ECAM MemoryRegion 大小上限并暴露为 SysBus MMIO |
| `hw/pci/pcie_host.c:54-70` | `pcie_mmcfg_data_read` | ECAM 读：`pcie_dev_find_by_mmcfg_addr` 查设备，`PCIE_MMCFG_CONFOFFSET` 取偏移，调 `pci_host_config_read_common`；无设备返回 `~0x0` |
| `hw/pci/pcie_host.c:73-84` | `pcie_host_init` | `memory_region_init_io(&e->mmio, ..., &pcie_mmcfg_ops, e, "pcie-mmcfg-mmio", PCIE_MMCFG_SIZE_MAX)` |
| `hw/pci/pci_host.c:99` | `pci_host_config_read_common` | 配置空间读的公共裁剪实现，触发 `trace_pci_cfg_read` |

## 二、内存入口（MMIO / IO 窗口与未映射背景行为）

| 位置 | 符号 | 作用 |
|---|---|---|
| `hw/pci-host/gpex.c:111-112` | `memory_region_init(&s->io_mmio, ..., "gpex_mmio", UINT64_MAX)`、`io_ioport`(64 KiB) | 底层 PCI 地址空间视图：总线主控访问未映射地址时返回事务失败 |
| `hw/pci-host/gpex.c:114-129` | `allow_unmapped_accesses`（默认 true，`gpex.c:150-158`） | 用 `unassigned_io_ops` 包一层 `_window` 容器，CPU 访问未映射窗口读回 `-1`、写被忽略（x86/Linux 习惯行为），真实 PCI MR 作为子区域挂在其上 |
| `system/ioport.c:44-59` | `unassigned_io_read` / `unassigned_io_ops` | 未映射读返回 `-1ULL`、写为空操作，`DEVICE_NATIVE_ENDIAN` |
| `hw/pci-host/gpex.c:136-138` | `pci_register_root_bus(..., "pcie.0", gpex_set_irq, pci_swizzle_map_irq_fn, ..., &s->io_mmio, &s->io_ioport, 0, 4, TYPE_PCIE_BUS)` | 把上述 IO/MMIO 视图注册成根总线 `pcie.0`（bus 0，4 条 INTx  swizzle） |
| `hw/pci-host/gpex.c:88-110` | 注释 | 明确区分 `io_mmio` 与 `io_mmio_window`：前者给总线主控，后者给 CPU 访问 |

## 三、中断入口（INTx 路由与 GSI 注入）

| 位置 | 符号 | 作用 |
|---|---|---|
| `hw/pci-host/gpex.c:131-134` | `sysbus_init_irq(sbd, &s->irq[i])` 与 `s->irq_num[i] = -1` | 初始化 4 条 SysBus IRQ 线并把 INTx→GSI 映射预置为禁用（`-1`） |
| `hw/pci-host/gpex.c:44-49` | `gpex_set_irq` | 作为 `pci_register_root_bus` 的 irq_handler：设备拉低/拉高 INTx 时转发 `qemu_set_irq(s->irq[irq_num], level)` |
| `hw/pci-host/gpex.c:61-75` | `gpex_route_intx_pin_to_irq` | 由 `pci_bus_set_route_irq_fn`（`gpex.c:140`）挂接，按 pin 查 `irq_num[pin]`；`<0` 返回 `PCI_INTX_DISABLED`，否则 `PCI_INTX_ENABLED` |
| `hw/pci-host/gpex.c:51-59` | `gpex_set_irq_num` | 由板级代码（如 `gpex-acpi.c`/arm virt 机器）设置每个 pin 对应的 GSI |
| `hw/pci-host/gpex-acpi.c:10-45,128-208` | `acpi_dsdt_add_pci_route_table` / `acpi_dsdt_add_gpex` | 在 ACPI DSDT 中声明 ECAM/MMIO/PIO 窗口与 IRQ 路由 |

## 四、x86 q35 实验边界

`geek-eda:pcie` 仅含 `qemu-system-x86_64`，x86 PC 机器使用 `hw/pci-host/q35.c` 的 `q35-pcihost` + MCH，而非 ARM `virt` 使用的 `gpex-pcihost`。两者共享 `PCIE_HOST_BRIDGE` 基类（`hw/pci/pcie_host.c`）、`pci_register_root_bus` / `pci_root_bus_new` 与 `unassigned_io_ops` 的设计模式；本实验在 q35 上采 `memory_region_ops_read` + `pci_cfg_read` trace，对照一次真实 MMIO 读与配置读的 MemoryRegion 路径，不宣称在 x86 上运行了 gpex 设备本身。

| 位置 | 符号 | 作用 |
|---|---|---|
| `hw/pci-host/q35.c:47-70` | `q35_host_realize` | 挂 CF8/CFC 端口，创建 `pcie.0` 根总线并 realize MCH |
| `hw/pci-host/q35.c:310-330` | `pcie_host_mmcfg_update` | 按固件/内核给出的基址与长度映射 ECAM |
