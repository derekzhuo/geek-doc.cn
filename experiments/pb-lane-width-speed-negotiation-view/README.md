# PCIe 链路宽度与速率：寄存器与带宽账

**对应教程**：https://geek-doc.cn/pcie/beginner/pb-lane-width-speed-negotiation-view.html

本实验有两个彼此独立的部分：

1. 在一次性 Q35 虚拟机中读取四个 `pcie-root-port` 的 PCIe 配置空间。启动参数分别把端口模型设为 `2.5GT/s x1`、`5GT/s x4`、`8GT/s x8`、`16GT/s x16`，采集原始配置空间、`lspci -vv` 和 sysfs 值。
2. 用 `bandwidth.py` 复算 Gen1–5、x1/x4/x8/x16 的线路编码后容量，以及指定前提下的 64 位地址 Memory Write TLP 载荷占比。

QEMU 的 `x-speed`、`x-width` 是设备模型属性。客户机读到的 `LnkCap`、`LnkSta` 是虚拟配置空间中的值，不是真实主板的 LTSSM 协商结果，也不是物理 Lane、信号完整性、实际链路训练或吞吐测量。不要把这里的数字当成 x1/x4/x8/x16 真机对照实验。

本次四个根端口的速率/宽度依次为 `2.5GT/s x1`、`5GT/s x4`、`8GT/s x8`、`16GT/s x16`，`LnkCap` 与 `LnkSta` 的对应字段一致，`LT/DLLA` 均为 `0/0`。四个下游 `edu` 只有 MSI 能力、没有 PCI Express capability，因此不在寄存器解析结果中，也不能当作完成真实链路协商的 Express 端点。

## 环境

- QEMU 8.2.2，`qemu-img` 与 `cloud-localds`
- Ubuntu noble amd64 cloud image；客户机需要 pciutils（`lspci`）
- Python 3，仅主机侧解析和计算脚本使用标准库
- 无 `/dev/kvm` 时脚本自动使用 TCG；启动和 cloud-init 会较慢

基础镜像不会被修改：`run.sh` 为每次启动创建临时 qcow2 overlay 和 cloud-init seed，客户机采集结束后自动关机。

## 复现

```bash
GUEST_IMAGE=/path/to/noble-server-cloudimg-amd64.img ./run.sh
python3 parse_lspci.py results/link-registers.guest.log \
  --csv results/link-registers.csv | tee results/parsed-links.txt
python3 bandwidth.py \
  --line-csv results/theoretical-bandwidth.csv \
  --tlp-csv results/tlp-efficiency.csv | tee results/bandwidth-calculations.txt
```

本次在 `geek-eda:pcie` 镜像内执行时，`GUEST_IMAGE` 默认为 `/opt/guest/noble-server-cloudimg-amd64.img`。也可以从宿主机直接运行，但需提供同名依赖。

## 文件

- `run.sh`：创建一次性虚拟机并保存串口日志、QEMU 版本和拓扑参数。
- `guest-collect.sh`：在客户机内执行 `lspci` 并读取 sysfs。
- `parse_lspci.py`：从 `lspci -D -nnxxx` 的原始十六进制配置空间遍历 capability 链，定位 PCI Express capability，解码 `LnkCap`、`LnkSta` 与 Max Payload Size。
- `bandwidth.py`：输出理论容量和 MWr 包结构账。
- `results/link-registers.guest.log`：完整客户机输出，包含 `lspci -D -nnvv` 与 `lspci -D -nnxxx`。
- `results/link-registers.csv`：解析后的寄存器原始值和字段。
- `results/theoretical-bandwidth.csv`、`results/tlp-efficiency.csv`：可复算表格。

## 计算口径

`GB/s` 均指 `10^9 B/s`。Gen1/2 使用 `8b/10b`，效率为 `8/10`；Gen3/4/5 使用 `128b/130b`，效率为 `128/130`。表中是单方向、扣除线路编码后的理论容量，不含 TLP、DLLP、流控、确认、包间隙、重传、交换争用、软件和业务元数据开销。Gen6 的 PAM4、FLIT/FEC 不能直接沿用这张表。

TLP 示例明确采用：64 位地址 Memory Write，4 DW（16 B）头，无 TLP Prefix，可选 ECRC 为 0 或 4 B，数据链路层序列号 2 B、LCRC 4 B。ECRC 的两种取值是并列的计算假设，不表示本次虚拟机启用了 ECRC。它不含物理层帧符号、ACK/流控 DLLP、有序集、包间隙和重传，也不是读事务或端到端应用吞吐。

寄存器字段位置以 PCI-SIG《PCI Express Base Specification》的 PCI Express Capability Structure 为准：`LnkCap` 位于 capability 偏移 `0x0c`，`LnkSta` 位于 `0x12`；Linux UAPI 头文件 `include/uapi/linux/pci_regs.h` 中的 `PCI_EXP_LNKCAP`、`PCI_EXP_LNKSTA`、速率和宽度掩码可交叉核对。规范版本敏感的编码与字段定义应分别查 Rev 1.1/2.0、Rev 3.0–5.0 的 Physical Layer、Transaction Layer、Data Link Layer 和配置空间章节。
