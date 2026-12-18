#!/usr/bin/env bash
set -euo pipefail

OUT=/out
XV6=/opt/xv6
QEMU=qemu-system-riscv64

mkdir -p "$OUT"
exec > >(tee "$OUT/experiment.log") 2>&1

echo "=== date ==="
date -u '+%Y-%m-%dT%H:%M:%SZ'
echo "=== versions ==="
sha256sum "$XV6/kernel/memlayout.h"
"$QEMU" --version | head -1
riscv64-unknown-elf-gcc --version | head -1

echo "=== machine properties ==="
"$QEMU" -machine virt,help 2>&1

echo "=== source: memlayout.h ==="
nl -ba "$XV6/kernel/memlayout.h"
echo "=== source: kernel.ld ==="
nl -ba "$XV6/kernel/kernel.ld" | sed -n '1,50p'
echo "=== source: vm.c ==="
nl -ba "$XV6/kernel/vm.c" | sed -n '20,50p'
echo "=== source: start.c timer ==="
nl -ba "$XV6/kernel/start.c" | sed -n '54,67p'
echo "=== source: device constants and accesses ==="
grep -n -E 'UART0|VIRTIO0|PLIC|CLINT|PHYSTOP' \
  "$XV6/kernel/uart.c" "$XV6/kernel/virtio_disk.c" \
  "$XV6/kernel/plic.c" "$XV6/kernel/plic.h" 2>/dev/null || true

for mem in 64 128 256; do
  echo "=== dumpdtb m=${mem}M ==="
  "$QEMU" -display none -machine virt,dumpdtb="$OUT/virt-${mem}m.dtb" -m "${mem}M"
done

echo "=== info mtree, 128M, bios none, frozen before boot ==="
printf 'info mtree\nquit\n' | timeout 15s "$QEMU" \
  -display none -machine virt -m 128M -bios none -S \
  -monitor stdio -serial none -parallel none \
  > "$OUT/info-mtree.log" 2>&1

echo "=== info qtree, 128M, bios none, frozen before boot ==="
printf 'info qtree\nquit\n' | timeout 15s "$QEMU" \
  -display none -machine virt -m 128M -bios none -S \
  -monitor stdio -serial none -parallel none \
  > "$OUT/info-qtree.log" 2>&1

rm -rf /tmp/xv6-build
cp -a "$XV6" /tmp/xv6-build
cd /tmp/xv6-build
make -j2 kernel/kernel fs.img > "$OUT/build.log" 2>&1

echo "=== kernel symbols ==="
riscv64-unknown-elf-nm -n kernel/kernel | grep -E ' (_entry|etext|end)$' \
  | tee "$OUT/kernel-symbols.txt"
riscv64-unknown-elf-objdump -h kernel/kernel | sed -n '1,28p' \
  > "$OUT/kernel-sections.txt"

set +e
(sleep 8; printf 'ls\n'; sleep 3) | timeout 25s "$QEMU" \
  -machine virt -bios none -kernel kernel/kernel -m 128M -smp 1 -nographic \
  -global virtio-mmio.force-legacy=false \
  -drive file=fs.img,if=none,format=raw,id=x0 \
  -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0 \
  > "$OUT/xv6-boot.log" 2>&1
boot_rc=$?
set -e
echo "xv6 boot timeout wrapper rc=$boot_rc (124 means the expected timeout ended the live session)"
grep -q 'xv6 kernel is booting' "$OUT/xv6-boot.log"
grep -q 'init: starting sh' "$OUT/xv6-boot.log"
grep -q 'README' "$OUT/xv6-boot.log"
echo "BOOT_EVIDENCE_OK"
