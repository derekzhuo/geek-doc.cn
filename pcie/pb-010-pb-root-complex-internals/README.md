# PB-010 Root Complex internals: QEMU gpex host bridge source walk + q35 trace window

配套文章：`pcie/intermediate/pb-root-complex-internals.md`（站内）。

- 环境：`geek-eda:pcie` 容器（QEMU 8.2.2 / TCG），镜像内 `/opt/guest/noble-server-cloudimg-amd64.img`。
- 启动方式：直接内核 + initrd 钩子（`extract-kernel.sh` 取出 vmlinuz/initrd，`make_initrd.py` 把 `guest-collect.sh` 与 `param.conf` 追加进 initrd；不经过 systemd/cloud-init）。
- 采集：guest 从 chroot 里读 MCH `00:00.0` 的 PCIEXBAR（0x60）、EDU `00:02.0`（1234:11e8）配置头，并对 BAR0（`resource0`）做两次 mmap 读；host 侧在 `PB010_TRACE_REQUEST`→`PB010_TRACE_END` 窗口内用 QMP 开关 `memory_region_ops_read` 与 `pci_cfg_read` 两个 trace 事件。

## 复现

```bash
docker run --rm -v "$PWD":/work -w /work geek-eda:pcie bash -c 'bash extract-kernel.sh'
docker run --rm -v "$PWD":/work -w /work -e QEMU_TIMEOUT=900 geek-eda:pcie bash -c 'bash run.sh'
```

## 产物

| 文件 | 内容 |
|---|---|
| `results/run1.log` | 客户机串口采集 + trace 摘要 + 选中的 trace 行（151 行） |
| `results/guest.log` | 客户机采集原始输出（ttyS1） |
| `results/decoded-trace.txt` | 配置读 / MMIO 读与 trace 的对照摘要 |
| `results/qemu.trace.gz` | trace 原始记录（窗口内 158 行，gzip） |
| `results/qmp-trace-control.txt` | QMP 开关事件的回执 |
| `results/environment.txt` `topology-args.txt` `boot.log` `exit-status.txt` | 环境与退出状态 |

## 实测结果（2026-12-29 UTC）

- `MCH_ID=29c08086`（8086:29c0），`MCH_PCIEXBAR_LOW=b0000001` → ECAM 基址 `0xb0000000`、Enable=1，窗口 256 MiB（`b0000000-bfffffff : PCI ECAM 0000 [bus 00-ff]`）。
- 配置读（窗口内 4 次）：`pci_cfg_read edu 00:02.0 @0x10 -> 0xfea00000`、`@0x0 -> 0x11e81234`、`@0x4 -> 0x100103`、`pci_cfg_read mch 00:00.0 @0x60 -> 0xb0000001`；四次都伴随 `memory_region_ops_read ... addr 0xcfc ... name 'pci-conf-data'`（本次启动内核报 `PCI: Using configuration type 1`，走 CF8/CFC，而非 ECAM）。
- MMIO 读（窗口内 2 次）：`memory_region_ops_read cpu 0 ... addr 0xfea00000 value 0x10000ed size 4 name 'edu-mmio'`、`addr 0xfea00004 value 0x0 size 4 name 'edu-mmio'`，与 guest mmap 读回的 `0x010000ed` / `0x00000000` 一致。
- 负对照：`mmap` 2 MiB 超过 `resource0` 的 1 MiB 窗口，被拒（`ValueError: mmap length is greater than file size`）。
- 边界：x86 q35 走的是 `q35-pcihost` + MCH，不是 ARM virt 的 `gpex-pcihost`；`gpex.c` 作为通用 host bridge 参考走读，trace 只证明 QEMU 设备模型 / MemoryRegion 层的读写路径，不是真机链路抓包。
