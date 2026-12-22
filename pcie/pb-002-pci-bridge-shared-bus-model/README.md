# PB-002：PCI 桥与共享总线实验

**对应教程**：https://geek-doc.cn/pcie/beginner/pb-pci-bridge-shared-bus-model.html（上线后生效）

本实验用一台一次性 QEMU i440FX 虚拟机建立两级传统 PCI-PCI 桥，读取总线号、桥窗口和端点 BAR，并通过 `edu` 设备检查 CPU 经桥树访问 MMIO 的结果。客户机使用临时系统盘 overlay，不修改宿主机磁盘，也不写任何 PCI 配置空间。

## 环境依赖

- Linux 主机，QEMU 8.2.2 或兼容版本，`qemu-img`、`cloud-localds`、`sha256sum`、`timeout`。
- 一份 Ubuntu 24.04 noble amd64 cloud image，默认路径为 `/opt/guest/noble-server-cloudimg-amd64.img`，可用 `GUEST_IMAGE` 覆盖。
- 客户机内需要 `pciutils` 与 Python 3。Ubuntu cloud image 已包含本实验所需工具；脚本通过 cloud-init 以 root 执行采集。
- 有 `/dev/kvm` 时使用 KVM，否则自动退回 TCG。两种模式的设备拓扑相同，运行时间会有差异。

## 运行

```bash
GUEST_IMAGE=/path/to/noble-server-cloudimg-amd64.img bash run.sh
```

可用环境变量：

- `GUEST_IMAGE`：客户机 qcow2 镜像路径。
- `QEMU_BIN`：QEMU 可执行文件，默认 `qemu-system-x86_64`。
- `QEMU_TIMEOUT`：单次启动与采集的超时秒数，默认 900。
- `RESULTS_DIR`：结果目录，默认脚本旁的 `results/`。
- `KEEP_WORK=1`：保留临时 overlay 和 cloud-init ISO，仅供调试。

虚拟机没有网络，追加的 8 MiB 磁盘由临时文件支持。采集结束后客户机会关机，临时目录自动删除。

## 拓扑

```text
00:00.0 i440FX Host bridge，根总线 00
+- 00:03.0 PCI-PCI bridge，Primary/Secondary/Subordinate = 00/01/02
|  +- 01:02.0 edu A
|  \- 01:01.0 PCI-PCI bridge，P/S/S = 01/02/02
|     +- 02:01.0 edu B
|     \- 02:02.0 virtio-blk-pci
\- 00:04.0 virtio-blk-pci（根总线上的对照设备）
```

## 输出

- `results/environment.txt`：QEMU、Python、客户机镜像哈希和加速模式。
- `results/topology.txt`：QEMU 设备拓扑。
- `results/registers.jsonl`：从客户机 sysfs `config` 读取的原始字段。
- `results/decoded-windows.txt`：脚本解码后的 P/S/S、三组窗口与原始 dword。
- `results/endpoint-resources.txt`：桥自身 BAR 与端点资源区间。
- `results/mmio-access.txt`：两个 `edu` 的 BAR、设备 ID、liveness 写入与读回。
- `results/pb002.guest.log`：完整客户机采集输出。
- `results/exit-status.txt`：QEMU 返回码与采集完成标记。

重新解码已有日志，不需要再次启动虚拟机：

```bash
python3 decode_bridge.py results/pb002.guest.log
```

## 本次运行观察

本次环境为 QEMU 8.2.2、TCG、客户机 Linux 6.8.0-147-generic、pciutils 3.10.0。两级桥的关键读数如下：

| 桥 | P/S/S | I/O 窗口 | 非预取 Memory 窗口 | Prefetchable Memory 窗口 |
|---|---|---|---|---|
| `00:03.0` | `00/01/02` | `0xc000-0xcfff` | `0xfe600000-0xfe9fffff` | `0xfe000000-0xfe1fffff` |
| `01:01.0` | `01/02/02` | `0xc000-0xcfff` | `0xfe600000-0xfe7fffff` | `0xfe000000-0xfe1fffff` |

`01:02.0` 的 edu A 位于第一级桥的 Secondary Bus 01，`02:01.0` 的 edu B 位于第二级桥的 Secondary Bus 02。两者的设备 ID 均读为 `0x010000ed`，向 liveness 寄存器写入 `0x12345678` 后均读回 `0xedcba987`。

这些结果说明本次虚拟系统中 CPU 对两个 edu 的 MMIO 访问可用。实验没有逐跳抓取 PCI 事务，没有收窄或关闭桥窗口做对照，也没有进行 I/O 端口访问测试，因此不能据此断言每个窗口的过滤行为、I/O 转发或真实 PCI 电气时序都已得到独立验证。QEMU 的共享总线模型也不用于推断真实硬件的仲裁延迟、信号完整性或带宽。
