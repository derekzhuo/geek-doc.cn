# PB-009：RC、Root Port、Switch 与端点拓扑实验

对应教程：https://geek-doc.cn/pcie/beginner/pb-rc-switch-ep-first-lab.html

这个实验启动一台 Q35 虚拟机，加入两个 PCIe 根端口、两个 QEMU Switch 模型、两个 `edu` 设备和一个 NVMe 控制器。根端口 0 下的第一级 Switch 有两个下游端口：一个连接 `edu`，另一个级联第二级 Switch 和 NVMe；根端口 1 直接连接另一个 `edu`。客户机通过第二个串口输出 `lspci` 树、完整配置空间、驱动绑定和 NVMe 设备节点，不配置登录账号、密码、SSH 密钥或网络接口。

## 复现环境

- `qemu-system-x86_64`、`qemu-img`、`cloud-localds`、`sha256sum`、`ps`。
- 一份 Ubuntu 24.04 noble amd64 cloud image（qcow2）。本次使用的镜像 SHA-256 为 `04e8f2461a16a44e78a370284471f29616cdd9baf1893df25807b71f985b6c94`，镜像文件不随代码提交。
- 客户机内需要 `lspci`（pciutils）。本次镜像已经包含该工具；使用其他云镜像时请先确认。

脚本在有 `/dev/kvm` 时使用 KVM，否则使用 TCG。不需要 root 权限，但当前用户需要能访问 KVM 设备；没有 KVM 时启动会慢一些。

## 运行

```bash
export GUEST_IMAGE=/path/to/noble-server-cloudimg-amd64.img
./run.sh
```

默认单次启动时限为 900 秒。TCG 环境较慢时可以增大时限：

```bash
QEMU_TIMEOUT=1200 ./run.sh
```

系统盘使用临时 qcow2 overlay，NVMe 使用新建的 64 MiB 临时 qcow2 后端；两者和 NoCloud 初始化 ISO 都位于临时目录，基础云镜像不会被写入。客户机完成收集后自动关机，脚本随后删除临时目录。排查启动问题时可以设置 `KEEP_WORK=1` 保留 overlay。

如果需要终止仍在运行的实验，在启动 QEMU 的同一环境中执行：

```bash
./stop.sh
```

如果 `run.sh` 运行在容器里，也要在同一个容器或 PID 命名空间内执行该脚本；在宿主机上直接运行无法识别容器内的 PID。停止脚本只终止 `results/qemu.pid` 中记录、且进程命令匹配 `pb009-switch-topology` 的 QEMU，不操作其他虚拟机。

## 输出文件

- `results/environment.txt`：QEMU、qemu-img、基础镜像摘要、加速方式和时限。
- `results/topology-args.txt`：实际使用的机型与设备参数。
- `results/exit-status.txt`：QEMU 退出码与收集完成标记。
- `results/switch-topology.guest.log`：客户机完整输出，包括 `lspci -tv`、`lspci -D -nn`、`lspci -D -nnvv`、`lspci -k`、PCI 设备与驱动摘要、NVMe 设备节点和块大小。
- `results/switch-topology.boot.log`：第一个串口的启动日志，已在 `.gitignore` 中忽略；需要排查启动过程时保留在本机。

## 本次观察

在 QEMU 8.2.2、pciutils 3.10.0、Ubuntu 24.04.5 和 Linux `6.8.0-147-generic` 的 TCG 环境中，根端口 `00:02.0` 的 Bus 范围为 `primary=00, secondary=01, subordinate=06`，第二个根端口 `00:03.0` 为 `secondary=07, subordinate=07`。第一级 Switch 上游口位于 `01:00.0`，两个下游口位于 `02:00.0` 和 `02:01.0`；`edu A` 位于 `03:00.0`。第二级 Switch 上游口和下游口分别位于 `04:00.0`、`05:00.0`，NVMe 位于 `06:00.0`；根端口 1 直连的 `edu B` 位于 `07:00.0`。

NVMe 控制器显示 `Express (v2) Endpoint`，绑定 `nvme` 驱动，并出现 `/dev/nvme0` 与 `/dev/nvme0n1`；64 MiB 后端对应 `131072` 个 512 字节扇区。两个 `edu` 位于 PCIe 拓扑下游，但详细配置空间没有 Express capability，应理解为 PCI 兼容教学设备。重新运行时，总线号可能随固件、设备顺序和 Linux 枚举结果变化，应以实际日志中的树和 Bus 范围为准。

## 解释边界

这些日志描述 QEMU 提供的虚拟 PCIe 拓扑、配置空间和 Linux 枚举结果。它们不能证明真实主板上的链路训练、信号完整性、Lane 宽度、物理带宽、交换转发延迟或热插拔电气行为。QEMU 报告的 Link 字段也只是设备模型提供的能力和状态，不应改写成实测链路速率。
