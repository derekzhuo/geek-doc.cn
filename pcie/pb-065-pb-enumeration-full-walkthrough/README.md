# PB-065：PCIe 枚举日志全流程阅读实验

对应教程：https://geek-doc.cn/pcie/beginner/pb-enumeration-full-walkthrough.html

这个实验启动一台一次性 Q35 虚拟机，在两个根端口、两级 QEMU Switch、两个 `edu` 和一个 NVMe 控制器上采集同一次冷启动的内核日志与最终 PCI 状态。重点不是再次搭建拓扑，而是对照：

- 内核何时打印设备身份、类型、桥 Bus 范围和窗口；
- 何时出现桥窗口资源需求与 `assigned` 记录；
- 最终配置空间、sysfs resource、`/proc/iomem` 和驱动链接是否相互吻合；
- 哪些结论有逐事件日志支持，哪些只能由最终状态反推。

客户机不配置登录账号、密码、SSH 密钥或网络接口。NoCloud 初始化在 runcmd 阶段等待 5 秒后开始采集，随后自动关机。

## 依赖

- `qemu-system-x86_64`、`qemu-img`、`cloud-localds`、`sha256sum`、`awk`、`grep`、`nl`、`wc`。
- 一份 Ubuntu 24.04 noble amd64 cloud image（qcow2）。本次镜像 SHA-256 为 `04e8f2461a16a44e78a370284471f29616cdd9baf1893df25807b71f985b6c94`，镜像文件不随代码提交。
- 客户机内需要 `pciutils`、`util-linux` 和 `systemd`。本次 Ubuntu 24.04.5 云镜像已经具备。

有 `/dev/kvm` 时使用 KVM，否则使用 TCG。本次在 Linux 容器内运行，无 `/dev/kvm`，使用 TCG；QEMU 为 2 vCPU、1024 MiB 内存。

## 运行

```bash
export GUEST_IMAGE=/path/to/noble-server-cloudimg-amd64.img
./run.sh
```

默认单次启动时限为 900 秒。TCG 环境较慢时可以增大时限：

```bash
QEMU_TIMEOUT=1200 ./run.sh
```

系统盘使用临时 qcow2 overlay，NVMe 使用新建的 64 MiB 临时 qcow2 后端；二者与 NoCloud ISO 都位于临时目录，基础镜像不会被写入。需要保留临时目录排查启动问题时设置 `KEEP_WORK=1`。

终止仍在运行的实验时，在启动 QEMU 的同一环境执行 `./stop.sh`。若 QEMU 运行在容器中，停止命令也要进入同一容器或 PID 命名空间。停止脚本只处理 `results/qemu.pid` 中记录且命令匹配 `pb065-enumeration` 的进程。

## 输出

`results/enumeration.guest.log` 是第二个串口的完整客户机记录，包含采集上下文、内核日志、`lspci`、桥窗口、capability 摘要、sysfs resource、驱动链接、I/O 内存与端口。`split-log.sh` 会按 `===== 标题 =====` 分成以下便于检索的文件：

- `kernel-log.txt`：本次启动内核日志。`dmesg -b` 在本次 cloud-init 环境返回 1，因此实际使用 `journalctl -k -b -o short-monotonic --no-pager`；首条为 `[0.000000]` 的 Linux version 记录，共 693 行内核日志（含 3 行不带时间戳的续行）。
- `dmesg-raw.txt`：从上述记录中提取的原始时间戳行，未改写时间戳或正文。
- `pci-dmesg-events.numbered.txt`：带 `dmesg-raw.txt` 行号的 PCI、NVMe、AHCI 等相关行，仅用于检索，不是完整调用栈。
- `pci-event-index.txt`：客户机总日志的行号索引和阅读提示。
- `lspci-tree.txt`、`lspci-bdf.txt`、`lspci-full.txt`：拓扑树、BDF 列表和完整配置空间。
- `bridges.txt`、`capabilities.txt`：桥 Bus/窗口/驱动摘要和最终 capability 链摘要。
- `sysfs-resource.txt`、`drivers-sysfs.txt`：按 BDF 排序的 resource 与驱动链接结果。
- `iomem.txt`、`ioports.txt`：处理器地址空间和 I/O 端口布局。
- `environment.txt`、`topology-args.txt`、`exit-status.txt`：工具版本、实际设备参数和运行状态。
- `enumeration.boot.log`：第一个串口的启动记录。
- `run1.log`：本次宿主机命令与执行输出。初次后处理遇到串口 CRLF 导致的分节匹配问题，QEMU 已正常退出，客户机采集结束标记也已通过检查，但脚本未执行到追加 `collection_marker=complete` 的步骤；修正 `split-log.sh` 后在同一份原始日志上重跑拆分，并在恢复处理中补齐完成状态，后续输出追加在同一文件中。公开副本仅把宿主用户名和绝对仓库路径规范化为 `runner`、`/work`，命令、时间、文件大小与退出码保持不变。

## 本次实际观察

环境为 QEMU 8.2.2、qemu-img 8.2.2、pciutils/lspci 3.10.0、Ubuntu 24.04.5 和客户机 Linux `6.8.0-147-generic x86_64`。实验开始于 2026-12-19（本地日期；`environment.txt` 使用 UTC），客户机在启动后约 317 秒开始用户态采集，约 362 秒结束；本文把这一区间称为 317–362 秒采集窗口。

| 设备 | 本次 BDF | primary / secondary / subordinate | 最终 Memory window |
|---|---|---|---|
| rp0 | `0000:00:02.0` | 00 / 01 / 06 | `fe400000-fe7fffff` |
| up0 | `0000:01:00.0` | 01 / 02 / 06 | `fe400000-fe7fffff` |
| d0 | `0000:02:00.0` | 02 / 03 / 03 | `fe600000-fe7fffff` |
| d1 | `0000:02:01.0` | 02 / 04 / 06 | `fe400000-fe5fffff` |
| up1 | `0000:04:00.0` | 04 / 05 / 06 | `fe400000-fe5fffff` |
| d2 | `0000:05:00.0` | 05 / 06 / 06 | `fe400000-fe5fffff` |
| rp1 | `0000:00:03.0` | 00 / 07 / 07 | `fe800000-fe9fffff` |

两个 `edu` 分别位于 `03:00.0` 和 `07:00.0`，BAR 0 分别为 `fe600000-fe6fffff`、`fe800000-fe8fffff`；NVMe 位于 `06:00.0`，BAR 0 为 `fe400000-fe403fff`，绑定 `nvme` 驱动。七个桥均绑定 `pcieport`。`/proc/iomem` 中对应区间与最终桥窗口、端点 BAR 相互吻合。

内核日志在约 3.49–3.73 秒打印设备身份、类型和桥范围；约 4.78–6.20 秒出现桥 I/O 需求、`assigned` 和 bus resource；`pcieport` 的 PME/AER 记录出现在约 6.73–6.83 秒，`nvme nvme0: pci function 0000:06:00.0` 出现在 15.490428 秒。

资源需求计算行的顺序是 `02:00.0 → 05:00.0 → 04:00.0 → 02:01.0 → 01:00.0 → 00:02.0 → 00:03.0`。它不是一份逐函数调用栈，也不能被解释成严格的深度优先递归顺序。类似的 `PCI bridge to [bus ...]` 文本会在扫描和资源更新的不同时间点重复出现，必须结合时间戳与后续 `assigned` 上下文阅读。

## 解释边界

默认内核日志没有记录每一次 VID/DID 配置读，也没有逐条打印 capability 链扫描过程。最终 `lspci -vv` 中的 Express、MSI/MSI-X、AER 等能力来自 317–362 秒采集窗口内读取的配置空间，不能说成内核日志在某个时刻逐项发现了它们。用户态 `lspci`、sysfs 和 `/proc/iomem` 是该窗口内读取的最终状态，不是 3–6 秒资源分配瞬间的同步快照。

这些结果只描述 QEMU 设备模型和本次 Ubuntu 内核。它们不能证明真实主板的固件策略、LTSSM、信号完整性、物理带宽、交换转发性能或热插拔电气行为；重新运行时 BDF 和资源地址也可能变化，应以新日志为准。
