# PB-003：PCI 地址空间（I/O、Memory、Prefetchable Memory）实测

在 QEMU 8.2.2 / TCG 的 i440FX + PIIX 客户机里采集三类 PCI 地址空间的证据。全部 PCI 配置访问都是只读，不改写 BAR、Command 或桥窗口；系统盘使用一次性 qcow2 overlay，不改动基础镜像。

## 文件

- `run.sh`：主机侧启动脚本，创建 overlay 与 cloud-init ISO、启动 QEMU、归一化串口日志并调用解码摘要。
- `guest-collect.sh`：客户机 cloud-init 采集脚本，输出 `lspci -D -nnvvv`、`/proc/ioports`、`/proc/iomem`、sysfs `config` 的 BAR 低位类型位解码和内核 PCI 资源日志。
- `decode_spaces.py`：从采集日志复核每条 BAR 的 `space` 与 Linux `resource` flags 是否一致。
- `results/run1.log`：本次客户机原始采集记录（LF 归一化）；同文件另存于公开站 `public/shots/pb-address-space-io-mem-prefetch/run1.log`。
- `results/`：其余结构化摘录与环境信息。

## 复现

需要 QEMU 8.2.2、`qemu-img`、`cloud-localds`、带 `pciutils` 的 Ubuntu noble amd64 cloud image。

```bash
GUEST_IMAGE=/path/to/noble-server-cloudimg-amd64.img bash run.sh
python3 decode_spaces.py results/run1.log
```

无 `/dev/kvm` 时自动使用 TCG；`QEMU_TIMEOUT` 可调整超时（默认 900 秒）。所有产物落在 `results/`。
