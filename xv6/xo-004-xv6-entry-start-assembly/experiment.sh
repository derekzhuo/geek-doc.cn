#!/usr/bin/env bash
set -euo pipefail

XV6_REF=/opt/xv6
XV6=/tmp/xv6-xo004
OUT=/out
WORK=/work/xo004

mkdir -p "$OUT"
rm -rf "$XV6"
cp -a "$XV6_REF" "$XV6"
cd "$XV6"

{
  echo "=== date UTC ==="
  date -u '+%Y-%m-%dT%H:%M:%SZ'
  echo "=== source commit ==="
  git -C "$XV6_REF" rev-parse HEAD
  echo "=== versions ==="
  qemu-system-riscv64 --version | head -1
  riscv64-unknown-elf-gcc --version | head -1
  gdb-multiarch --version | head -1
  echo "=== source hashes ==="
  sha256sum kernel/entry.S kernel/start.c
  echo "=== NCPU ==="
  grep -n '^#define NCPU' kernel/param.h
} > "$OUT/environment.log"

git -C "$XV6_REF" rev-parse HEAD > "$OUT/commit.txt"
: > "$OUT/baseline-diff.txt"
git -C "$XV6_REF" diff --exit-code > "$OUT/baseline-diff.txt"

make kernel/kernel fs.img > "$OUT/build.log" 2>&1
riscv64-unknown-elf-nm -n kernel/kernel \
  | grep -E ' (_entry|start|main|stack0)$' > "$OUT/kernel-symbols.txt"
{
  riscv64-unknown-elf-objdump -d kernel/kernel --disassemble=_entry
  riscv64-unknown-elf-objdump -d kernel/kernel --disassemble=start
} > "$OUT/entry-disassembly.txt"
{
  echo '===== kernel/entry.S ====='
  nl -ba kernel/entry.S
  echo '===== kernel/start.c ====='
  nl -ba kernel/start.c | sed -n '1,70p'
} > "$OUT/entry-start-source.txt"

start_qemu() {
  local smp="$1" serial="$2" port="$3" log="$4"
  qemu-system-riscv64 \
    -machine virt -bios none -kernel kernel/kernel -m 128M \
    -smp "$smp" -display none -serial "file:$serial" -monitor none \
    -S -gdb "tcp::$port" > "$log" 2>&1 &
  QEMU_PID=$!
  sleep 1
}

stop_qemu() {
  kill "$QEMU_PID" 2>/dev/null || true
  wait "$QEMU_PID" 2>/dev/null || true
}

start_qemu 1 "$OUT/entry-serial.log" 33441 "$OUT/entry-qemu.log"
set +e
timeout 30s gdb-multiarch -q -x "$WORK/gdb-entry.gdb" \
  > "$OUT/gdb-entry.raw.log" 2>&1
entry_rc=$?
set -e
stop_qemu
if [ "$entry_rc" -ne 0 ] || ! grep -q '=== CHECK 10' "$OUT/gdb-entry.raw.log"; then
  echo "entry GDB session failed: rc=$entry_rc" >&2
  exit 1
fi
{
  echo '$ gdb-multiarch -q -x gdb-entry.gdb'
  cat "$OUT/gdb-entry.raw.log"
} > "$OUT/gdb-entry.log"

start_qemu 2 "$OUT/harts-serial.log" 33442 "$OUT/harts-qemu.log"
set +e
timeout 30s gdb-multiarch -q -x "$WORK/gdb-harts.gdb" \
  > "$OUT/gdb-harts.raw.log" 2>&1
harts_rc=$?
set -e
stop_qemu
if [ "$harts_rc" -ne 0 ] || ! grep -q '=== HART STOP 2' "$OUT/gdb-harts.raw.log"; then
  echo "hart GDB session failed: rc=$harts_rc" >&2
  exit 1
fi
{
  echo '$ gdb-multiarch -q -x gdb-harts.gdb'
  cat "$OUT/gdb-harts.raw.log"
} > "$OUT/gdb-harts.log"

set +e
( sleep 6; printf 'ls\n'; sleep 3 ) | timeout 14s qemu-system-riscv64 \
  -machine virt -bios none -kernel kernel/kernel -m 128M -smp 1 -nographic \
  -global virtio-mmio.force-legacy=false \
  -drive file=fs.img,if=none,format=raw,id=x0 \
  -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0 \
  > "$OUT/xv6-boot.log" 2>&1
boot_rc=$?
set -e
echo "timeout_rc=$boot_rc" >> "$OUT/xv6-boot.log"
grep -q 'xv6 kernel is booting' "$OUT/xv6-boot.log"
grep -q 'init: starting sh' "$OUT/xv6-boot.log"
grep -q 'README' "$OUT/xv6-boot.log"

python3 "$WORK/verify_results.py" "$OUT" | tee "$OUT/verification.log"
