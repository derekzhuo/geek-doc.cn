# 内存读写 TLP：QEMU edu MMIO 实验

**对应教程**：https://geek-doc.cn/pcie/intermediate/pb-mrd-mwr-memory-tlp.html

这个实验通过 Linux sysfs 的 `resource0` 映射，对 QEMU `edu` PCI 设备的 BAR0 执行五次读和三次写：读取 ID 与 Liveness，再依次写入 `0x12345678`、`0xa5a55a5a`、`0x00000000` 并读回。客户机保存 BDF、配置空间、BAR 资源和寄存器值；QEMU 在探针执行前后通过 QMP 临时开启 `memory_region_ops_read` 与 `memory_region_ops_write`，记录设备模型收到的访问。

这些事件位于 QEMU 内存区域和设备模型层。日志里没有真实 PCIe 链路的 MRd、MWr、CplD 报文，也没有 Requester ID、Tag、Lower Address、Byte Count、DLL ACK 或物理层时序，不能把本实验称为链路抓包。

## 环境

- 运行 QEMU 的 Linux 环境：验证时为 QEMU 8.2.2。
- 客户机：从 Ubuntu 24.04 noble 云镜像提取的 Linux `6.8.0-147-generic`，2 vCPU、1024 MiB 内存。
- 启动方式：直接加载内核和本目录脚本生成的最小 initramfs；没有根磁盘、cloud-init 或完整用户态。
- 机器：q35；有可用 `/dev/kvm` 时使用 KVM，否则使用 TCG。
- 拓扑：一个 `pcie-root-port`，其下挂一个 `edu`，厂商/设备 ID 为 `1234:11e8`。
- 无网络接口。探针静态编译，客户机不需要 C 编译器或 pciutils。

## 准备

运行时需要 bash、gcc（能生成静态程序）、Python 3、QEMU 和 `sha256sum`。Debian/Ubuntu 上可安装：

```bash
apt-get install -y build-essential qemu-system-x86 python3 coreutils
```

还需要一个可直接引导的 Linux 内核。可以使用发行版已有的 `/boot/vmlinuz-*`，通过 `KERNEL_IMAGE` 指定；验证所用内核的 SHA-256 为：

```text
41ba36d860aa0b0cd995f4ca8856d80249b244577e704929b55be13fbd1ebd2f
```

如果从本次使用的 Ubuntu noble 云镜像提取，先记录镜像 SHA-256：

```text
04e8f2461a16a44e78a370284471f29616cdd9baf1893df25807b71f985b6c94
```

在 Linux 中还需要 `qemu-img`、`dd` 和 `debugfs`。下面的分区偏移只适用于上述镜像；换镜像后必须先用 `fdisk`、`parted` 或 `sfdisk` 重新确认起始扇区和长度。

```bash
mkdir -p .extract
qemu-img convert -O raw /path/to/noble-server-cloudimg-amd64.img .extract/guest.raw

# 本次镜像的 boot 分区：起始 LBA 227328，长度 1869825 个 512 字节扇区。
dd if=.extract/guest.raw of=.extract/boot.ext4 \
  bs=512 skip=227328 count=1869825 status=progress
debugfs -R 'ls -l /' .extract/boot.ext4
debugfs -R 'dump /vmlinuz-6.8.0-147-generic .extract/vmlinuz' \
  .extract/boot.ext4
```

提取完成后可以删除占用空间较大的 `.extract/guest.raw` 和 `.extract/boot.ext4`；`.extract/` 已在本目录的 `.gitignore` 中忽略。

## 运行

在本目录执行：

```bash
KERNEL_IMAGE=/path/to/vmlinuz ./run.sh
```

若内核已经放在 `.extract/vmlinuz`，直接执行 `./run.sh` 即可。`GUEST_IMAGE` 是可选项，只用于在 `results/environment.txt` 记录来源镜像名称和哈希，不会作为虚拟磁盘挂载。

也可以用 `RESULTS_DIR` 指定结果目录，用 `QEMU_TIMEOUT` 调整超时秒数，用 `QMP_PORT` 避开本机端口冲突。脚本自动启动并关闭客户机；失败时结束 QEMU 并清理临时目录。`KEEP_WORK=1` 可保留临时 initramfs 供排查。

## 文件

- `guest_init.c`：客户机 `/init`，查找 edu、保存 PCI 信息、映射 `resource0` 并执行固定访问序列。
- `make_initramfs.py`：生成包含 `/init` 的 newc/gzip 最小 initramfs。
- `run.sh`：准备内核引导与 trace 窗口、启动 QEMU、校验采集标记并整理结果。
- `results/environment.txt`：日期、内核与 QEMU 版本、内核哈希和加速器信息。
- `results/topology-args.txt`：机器、内核命令行和设备参数。
- `results/guest.log`：客户机 PCI 信息和完整探针输出。
- `results/memory-region.trace`：探针窗口内的内存区域事件。
- `results/edu-mmio.trace`：只保留 `edu-mmio` 的八条事件。
- `results/mmio-events.txt`：从原始事件提取的操作、地址、值和宽度。
- `results/memory-region-events.txt`、`results/tlp-keyword-events.txt`：MemoryRegion 事件定义与 TLP/Completion 关键词筛选结果。
- `results/trace-control.log`：QMP 开启和关闭事件的返回。
- `results/exit-status.txt`：QEMU 返回码与采集完成标记。

## 读法

`READ_RESULT` 和 `WRITE_SUBMITTED` 是客户机程序打印的标记。尤其 `WRITE_SUBMITTED` 只表示程序执行了存储操作并越过所用屏障，不表示设备已经处理，更不是 MWr 的 Completion。写入后的 `READ_RESULT` 才给出本次回读看到的设备模型状态。

本次 BAR0 基址为 `0xfe800000`。`memory_region_ops_*` 中的 `addr` 是这次 MemoryRegion 操作使用的地址，与客户机 BAR 窗口地址一致，不是从 0 开始的区域内偏移；减去 BAR0 基址后，才得到寄存器偏移 `0x00` 或 `0x04`。`size` 是访问宽度，`value` 是读返回值或写值。

两份日志没有共同的硬件时间戳，应按探针的固定操作顺序和唯一写入值对应，不用它们计算 MMIO 延迟或 TLP 往返时间。复现时应同时保存客户机输出和 QEMU trace：只有寄存器值，只能说明程序读到了什么；只有 QEMU 事件，也不能自行补上真实 TLP 头、Tag 或链路包数。
