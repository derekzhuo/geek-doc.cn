#!/usr/bin/env bash
# 以 Alpine netboot initramfs 为底，塞入 virtio-net 模块与场景化 init，重新打包
set -eu
cd "$(dirname "$0")"

ASSETS=assets
OUT="$ASSETS/initramfs.cpio.gz"
WORK=work/initramfs

echo ">> 解开 netboot initramfs"
rm -rf "$WORK"
mkdir -p "$WORK"
gzip -dc "$ASSETS/boot/initramfs-lts" | (cd "$WORK" && cpio -id 2>/dev/null)

echo ">> 放入自定义 init 与 DHCP 回调"
cp guest/init "$WORK/init"
chmod +x "$WORK/init"
mkdir -p "$WORK/usr/share/udhcpc"
cp guest/simple.script "$WORK/usr/share/udhcpc/simple.script"
chmod +x "$WORK/usr/share/udhcpc/simple.script"

echo ">> 放入 virtio-net 模块链"
mkdir -p "$WORK/lib/modules/riscv"
cp "$ASSETS"/mod-list/*.ko "$WORK/lib/modules/riscv/"

echo ">> 重新打包（newc + gzip）"
(cd "$WORK" && find . -print0 | cpio --null -o -H newc 2>/dev/null | gzip -9) > "$OUT"
ls -lh "$OUT"
echo ">> 完成：$OUT"
