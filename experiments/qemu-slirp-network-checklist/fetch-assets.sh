#!/usr/bin/env bash
# 下载 Alpine RISC-V netboot 资产并解出内核、initramfs、modloop
# 产物全部落在 assets/（已 gitignore），不入库、不改主机系统配置
set -eu

ALPINE_VERSION=3.22.8
BASE_URL="https://dl-cdn.alpinelinux.org/alpine/v3.22/releases/riscv64"
TARBALL="alpine-uboot-${ALPINE_VERSION}-riscv64.tar.gz"
KERNEL_RELEASE="6.12.115-0-lts"

cd "$(dirname "$0")"
mkdir -p assets work
cd assets

if [ ! -f "$TARBALL" ]; then
	echo ">> 下载 $TARBALL（约 45MB）"
	curl -fL --retry 3 -O "$BASE_URL/$TARBALL"
fi

echo ">> 解出内核、netboot initramfs 与 modloop"
tar xzf "$TARBALL" \
	"./boot/vmlinuz-lts" \
	"./boot/initramfs-lts" \
	"./boot/modloop-lts"

# RISC-V 的 vmlinuz 是 gzip 压缩的内核 Image，解压后交给 QEMU -kernel
gzip -dc boot/vmlinuz-lts > Image
echo ">> 内核 Image 就绪：$(ls -lh Image | awk '{print $5}')"

# modloop 是 squashfs，macOS 无内核挂载支持，用 7z 离线解包取模块
if [ ! -d modloop-extract ]; then
	echo ">> 用 7z 解开 modloop（squashfs）"
	7z x -y -omodloop-extract boot/modloop-lts >/dev/null
fi

MODS="modloop-extract/modules/${KERNEL_RELEASE}/kernel"
mkdir -p mod-list
for f in \
	drivers/virtio/virtio_ring.ko \
	drivers/virtio/virtio.ko \
	drivers/virtio/virtio_mmio.ko \
	drivers/virtio/virtio_pci_legacy_dev.ko \
	drivers/virtio/virtio_pci_modern_dev.ko \
	drivers/virtio/virtio_pci.ko \
	net/core/failover.ko \
	drivers/net/net_failover.ko \
	drivers/net/virtio_net.ko \
	net/packet/af_packet.ko; do
	cp "$MODS/$f" mod-list/
done
echo ">> virtio-net 依赖模块（10 个）已备齐："
ls mod-list/
