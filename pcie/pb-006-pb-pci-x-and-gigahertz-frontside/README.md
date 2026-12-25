# PB-006：PCI-X 分离事务与 PCIe Completion 模型——QEMU 取证包

配套文章：`pcie/intermediate/pb-pci-x-and-gigahertz-frontside.md`（极客工场 geek-doc.cn）。

## 本包验证什么

在一台一次性 QEMU 8.2.2 `q35` 客户机里挂一个 `pcie-root-port`（`00:1c.0`）与一个 PCIe NVMe 端点（`01:00.0`），采集：

1. `lspci -D -nnvvv`：PCI Express Capability（DevCap / DevCtl2 / LnkCap / LnkSta / LnkCap2 / AER / ACS）；
2. `/proc/iomem`：根总线 `PCI Bus 0000:00`、下游总线 `PCI Bus 0000:01`、ECAM 与端点 BAR0 窗口；
3. `setpci` 配置空间只读探针：Vendor/Device、Capabilities Pointer、Express Capability 偏移、`DevCap`、`LnkCap`、`LnkSta`；
4. QEMU `-trace "enable=pci_cfg_*,file=results/qemu.trace"`：客户机每次配置空间读与设备模型返回值的逐行记录，`decode_trace.py` 把探针读数与 trace 中最后一次同 BDF/同偏移的 `pci_cfg_read ... -> <value>` 逐项对齐。

## 样本关键读数（2026-12-25 UTC 采集）

| 项目 | 读数 |
|---|---|
| 根端口 `00:1c.0` | `Capabilities: [54] Express (v2) Root Port (Slot+)`，`LnkCap: 16GT/s, Width x32`，`LnkSta: 2.5GT/s, Width x1`，`DevCtl2: Completion Timeout: 50us to 50ms, TimeoutDis-` |
| 端点 `01:00.0` | `Capabilities: [80] Express (v2) Endpoint, MSI 00`，`DevCap: MaxPayload 128 bytes`，`LnkCap/LnkSta: 2.5GT/s, Width x1`，`DevCtl2: Completion Timeout: 50us to 50ms, TimeoutDis-` |
| `/proc/iomem` | `b0000000-bfffffff : PCI ECAM 0000 [bus 00-ff]`；`fe800000-fe803fff : 0000:01:00.0 / nvme` |
| QEMU trace 对应 | `pci_cfg_read nvme 01:00.0 @0x84 -> 0x10008000`（DevCap）、`@0x8c -> 0x411`（LnkCap）、`@0x92 -> 0x11`（LnkSta）、`pci_cfg_read pcie-root-port 00:1c.0 @0x66 -> 0x11`（根端口 LnkSta） |
| 解码断言 | `PB006_SUMMARY RESULT=PASS`（11 项配置读数与 trace 一致；19086 条 `pci_cfg_read` 行） |

`results/run1.log` 为客户机串口输出 + QEMU trace 摘录 + 解码摘要；`results/qemu.trace` 保留完整 19547 行原始 trace；`results/guest-serial.log` 为客户机纯串口输出。

## 复现

主机侧准备 QEMU 8.2.2、`qemu-img`、`cloud-localds`、Python 3 与 Ubuntu noble amd64 cloud image（本轮 SHA-256 `04e8f2461a16a44e78a370284471f29616cdd9baf1893df25807b71f985b6c94`），在 `geek-eda:pcie` 容器内执行：

```bash
GUEST_IMAGE=/opt/guest/noble-server-cloudimg-amd64.img bash run.sh
```

脚本创建临时 qcow2 overlay 与 NoCloud seed，不写基础镜像，无网络接口，客户机内所有操作只读（采集后 `poweroff -f`）。

复核已有记录而不重启虚拟机：

```bash
python3 decode_trace.py results/guest-serial.log results/qemu.trace
```

## 模拟边界（重要）

QEMU 直接以设备模型函数响应配置空间访问，`pci_cfg_read ... -> <value>` 表示「请求 + 设备侧返回值」的一一对应，**不等于** PCI-X Split Request / Split Completion 的波形，也不等于 PCIe 的独立 Request TLP 与 Completion TLP 报文。QEMU 不模拟 PCI-X 的 `Split Response` / `Split Completion` 握手、133 MHz 寄存器方式电气时序、PCIe 链路训练与 SerDes 均衡；文章中的协议与电气条款一律以 PCI-SIG 规范与 Linux 内核源码为准，本包只提供「继承者在软件可见寄存器层面的真实落点」与可复现的采集方法。
