# PB-007：总线术语地图——QEMU q35 复杂拓扑取证包

配套文章：[总线术语地图：Host Bridge、Root Complex、Switch 到 BDF 一次分清](https://geek-doc.cn/pcie/beginner/pb-bus-topology-terms-map.md)。

## 本包验证什么

在一台一次性 QEMU 8.2.2 `q35`（TCG）客户机里搭建 17 个 PCI/PCIe 设备的复杂拓扑，把术语逐项落到真实实例：

| 术语 | 本机实例（BDF） | 判据 |
|---|---|---|
| Host Bridge | `0000:00:00.0` | Class `0600`、Header Type `0x00`（q35 `mch`） |
| Root Complex（RC） | `00:00.0` + `00:1c.0`、`00:1c.1`、`00:1d.0` | Host Bridge 与 3 个 Root Port 的逻辑集合，不是单个 BDF |
| Root Port | `0000:00:1c.0`、`0000:00:1c.1`、`0000:00:1d.0` | Class `0604`、Header Type `0x01`、Express `Root Port (Slot+)`，`sec=01/05/07` |
| Switch Upstream Port | `0000:01:00.0` | Express `Upstream Port`，`x3130-upstream` |
| Switch Downstream Port | `0000:02:00.0`、`0000:02:01.0` | Express `Downstream Port (Slot+)`，`xio3130-downstream` |
| PCIe-to-PCI Bridge | `0000:05:00.0` | Express `PCI-Express to PCI/PCI-X Bridge`，`pcie-pci-bridge` |
| Endpoint（拓扑末端） | `03:00.0`、`04:00.0`、`06:01.0`、`07:00.0` | Header Type `0x00`、下游总线；其中 `04:00.0` 带 Express `Endpoint` |
| Function | `00:1c.0` + `00:1c.1`（同一 Device `1c`）；`00:1f.0/.2/.3` | BDF 最后一段 `.0`/`.1`；同 Device 多 Function |
| BDF | 全 17 个设备 | `lspci -D -nn` 的 `domain:bus:device.function` |
| ECAM | `b0000000-bfffffff : PCI ECAM 0000 [bus 00-ff]` | `/proc/iomem` 配置窗口，覆盖 bus 00–ff |

拓扑：

```
-[0000:00]-+-00.0
           +-01.0
           +-02.0
           +-1c.0-[01-04]----00.0-[02-04]--+-00.0-[03]----00.0
           |                               \-01.0-[04]----00.0
           +-1c.1-[05-06]----00.0-[06]----01.0
           +-1d.0-[07]----00.0
           +-1f.0
           +-1f.2
           \-1f.3
```

- `00:1c.0` 接两级 Switch：Upstream `01:00.0` → Downstream `02:00.0`（下挂 edu `03:00.0`）与 `02:01.0`（下挂 NVMe `04:00.0`）。
- `00:1c.1` 接 `pcie-pci-bridge` `05:00.0` → 传统 PCI rtl8139 `06:01.0`。
- `00:1d.0` 直连 edu `07:00.0`。
- `00:1c.0` 与 `00:1c.1` 是同一 Device 的两个 Function（`multifunction=on`）。

## 样本关键读数（2026-12-25 UTC 采集）

| 项目 | 读数 |
|---|---|
| 设备总数 | 17（`lspci -D -nn`） |
| `lspci -t` | 10 行树，`1c.0-[01-04]`、`1c.1-[05-06]`、`1d.0-[07]` |
| Header Type / CapPtr | `00:1c.0` `header_type=0x01 cap_ptr=0x54`；`01:00.0` `0x01 cap_ptr=0x90`；`04:00.0` `0x00 cap_ptr=0x40`；`06:01.0` `0x00 cap_ptr=0xdc` |
| ECAM | `b0000000-bfffffff : PCI ECAM 0000 [bus 00-ff]` |
| 配置访问记录 | `pci_cfg_read` 31279 条、`pci_cfg_write` 984 条（`results/qemu.trace` 32263 行） |
| 解码断言 | `PB007_SUMMARY checks=... trace=1 trace_bdf_match=1`、`PB007_SUMMARY RESULT=PASS` |
| 标注清单 | `results/terms-annotated.txt`：逐术语、逐 BDF 标注归属 |

## 复现

主机侧准备 QEMU 8.2.2、`qemu-img`、`cloud-localds`、Python 3 与 Ubuntu noble amd64 cloud image（SHA-256 `04e8f2461a16a44e78a370284471f29616cdd9baf1893df25807b71f985b6c94`），在 `geek-eda:pcie` 容器内执行：

```bash
GUEST_IMAGE=/opt/guest/noble-server-cloudimg-amd64.img bash run.sh
```

`run.sh` 创建临时 qcow2 overlay 与 NoCloud seed，无网络接口，客户机内所有操作只读（采集后 `poweroff -f`）。`QEMU_TIMEOUT` 默认 1200 秒，本机 TCG 实测约 9 分钟完成采集。

复核已有记录而不重启虚拟机：

```bash
SKIP_QEMU=1 bash run.sh
```

`decode_terms.py` 会重新生成 `results/decoded-summary.txt`、`results/terms-annotated.txt` 与 `results/run1.log`。

## 文件说明

- `run.sh`：启动 q35 客户机、采集并组装 `results/run1.log`；`SKIP_QEMU=1` 仅重组既有结果。
- `guest-collect.sh`：客户机只读采集脚本（`lspci -D -nn`、`lspci -t`、`lspci -tv`、`/proc/iomem`、17 个设备的配置头、`lspci -D -nnvvv`）。
- `decode_terms.py`：术语到实例的解码器，输出 PASS/FAIL 与逐项计数。
- `results/run1.log`：客户机串口输出 + QEMU 配置访问摘录 + 解码摘要（文章 termshot/exp-log 的逐字来源）。
- `results/qemu.trace`：完整 `pci_cfg_read` / `pci_cfg_write` 记录。
- `results/terms-annotated.txt`：逐术语、逐 BDF 的标注结果。
- `results/decoded-summary.txt`、`results/environment.txt`、`results/topology-args.txt`、`results/exit-status.txt`：摘要、环境、启动参数与退出状态。

## 模拟边界（重要）

QEMU 8.2.2 以 TCG 软件加速运行，不模拟真实 PCIe 链路的电气训练、LTSSM 状态迁移、SerDes 均衡，也不支持错误注入；`lspci` 读到的 `LnkCap` / `LnkSta` / Express Capability 是 QEMU 设备模型的寄存器值，不代表真机链路能力。本包证明的是：在 Linux 枚举后的配置空间与 `/proc/iomem` 视角下，各术语分别对应哪个 BDF、Class、Header Type、Express Capability 与树位置；不证明物理层链路质量或真实拓扑的带宽上限。
