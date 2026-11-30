# qemu-slirp-network-checklist：SLIRP 用户网络连不上网的五检查点复现

**对应教程**：<https://geek-doc.cn/soc-qemu/qemu-slirp-network-checklist.html>

QEMU 用户态网络（SLIRP，`-netdev user`）连不上网时，故障点分布在三个层面：QEMU 接线（网卡前端有没有挂上后端）、客户机内部（DHCP、DNS、默认路由）、主机侧（防火墙与可达性、网段规划）。本实验用一份自定义 initramfs（Alpine 3.22.8 的 RISC-V netboot 资产改造，约 5MB）启动真实 Linux 客户机，把五个检查点逐一做成「构造故障 → 取证 → 修复验证」的可复现脚本：

1. 漏 `-device` 网卡：SLIRP 后端存在但客户机没有 eth0，DHCP 无从发起；
2. DNS 配置：DHCP 下发 `10.0.2.3` 时域名解析正常，resolv.conf 写错为 `10.0.2.99` 后解析失败但 IP 连通仍在；
3. 默认路由：删除 `0.0.0.0/0` 后外网立即 Network unreachable，补回 `route add default gw 10.0.2.2` 恢复；
4. 主机侧可达性：客户机经 `10.0.2.2` 访问宿主服务，用监听开关做对照，并用 `restrict=on` 复现出站路径被整体切断的等价现象（本机无 root，不改 pf 持久配置）；
5. 网段冲突：两块网卡同挂默认 `10.0.2.0/24` 时路由表出现重复出口，第二个后端改用 `net=10.88.0.0/24` 后歧义消失。

客户机内证据来自 `ifconfig`、`route -n`、`cat /etc/resolv.conf`、`udhcpc`、`nslookup`、`ping`、`wget` 的真实串口输出；QEMU 侧证据来自 QMP 通道的 HMP 命令 `info network` 与 `info usernet`。

## 依赖

- QEMU（含 `qemu-system-riscv64`，实测 11.1.2）、`nc`（Unix 套接字）、`7z`（解开 squashfs 格式的 modloop）、`python3`（主机侧临时 HTTP 监听）、`curl`、`cpio`、`gzip`。
- macOS 与 Linux 均可运行；不需要 root，脚本不修改主机持久网络配置。

## 复现

```bash
chmod +x *.sh
./fetch-assets.sh        # 下载 Alpine 3.22.8 RISC-V netboot 资产到 assets/（约 45MB，已 gitignore）
./build-initramfs.sh     # 加入 virtio-net 模块链与场景化 init，生成 assets/initramfs.cpio.gz
./run.sh | tee run1.log  # 依次跑完五检查点（8 次启动，约 3-6 分钟）
```

每次启动的客户机串口在 `output/<名称>.serial`，QMP 原始返回与串口证据同时汇总进 `run1.log`。`assets/`、`work/`、`output/` 均已 gitignore，仓库只保留脚本与客户机 init 源文件。

## 目录

- `fetch-assets.sh`：下载并解包内核 Image、netboot initramfs、modloop 模块；
- `build-initramfs.sh`：把 `guest/` 脚本与 virtio-net 模块链打进自定义 initramfs；
- `guest/init`：客户机场景脚本，由内核命令行 `case=<名称>` 选择检查点；
- `guest/simple.script`：最小 udhcpc 回调，负责写地址、默认路由与 resolv.conf；
- `run.sh`：五检查点的编排、QMP 取证与主机监听开关。
