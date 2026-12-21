#!/usr/bin/env bash
set -euo pipefail

XV6_REF=/opt/xv6
XV6=/tmp/xv6-xo008
OUT=/out
WORK=/work/xo008
PORT=1234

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
  echo "=== QEMU machine ==="
  echo "qemu-system-riscv64 -machine virt -bios none -kernel kernel/kernel -m 128M -smp 1 -display none -serial file:serial.log -monitor none -global virtio-mmio.force-legacy=false -drive file=fs.img,if=none,format=raw,id=x0 -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0 -s -S"
  echo "=== source hashes ==="
  sha256sum kernel/proc.c kernel/proc.h kernel/syscall.c kernel/sysfile.c kernel/trap.c
  echo "=== SYS_read ==="
  grep -n 'SYS_read' kernel/syscall.h
} > "$OUT/environment.log"

git -C "$XV6_REF" rev-parse HEAD > "$OUT/commit.txt"
: > "$OUT/upstream-before.diff"
git -C "$XV6_REF" diff --exit-code > "$OUT/upstream-before.diff" || true

make clean > "$OUT/build.log" 2>&1
make -j2 CPUS=1 kernel/kernel fs.img >> "$OUT/build.log" 2>&1
riscv64-unknown-elf-nm -n kernel/kernel \
  | grep -E ' (_entry|main|myproc|cpus|proc|syscall|sys_read|argraw|argint|argaddr)$' \
  > "$OUT/kernel-symbols.txt"
{
  echo '===== kernel/sysfile.c: sys_read ====='
  nl -ba kernel/sysfile.c | sed -n '68,80p'
  echo '===== kernel/syscall.c: argument dispatch ====='
  nl -ba kernel/syscall.c | sed -n '34,70p;136,151p'
  echo '===== kernel/proc.h: trapframe and proc ====='
  nl -ba kernel/proc.h | sed -n '40,104p'
  echo '===== kernel/proc.c: myproc ====='
  nl -ba kernel/proc.c | sed -n '65,90p'
} > "$OUT/source-snapshot.txt"
riscv64-unknown-elf-objdump -d kernel/kernel --disassemble=sys_read \
  > "$OUT/sys_read-disassembly.txt"

qemu-system-riscv64 \
  -machine virt -bios none -kernel kernel/kernel -m 128M \
  -smp 1 -display none -serial "file:$OUT/serial.log" -monitor none \
  -global virtio-mmio.force-legacy=false \
  -drive file=fs.img,if=none,format=raw,id=x0 \
  -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0 \
  -s -S > "$OUT/qemu.log" 2>&1 &
QEMU_PID=$!
cleanup() {
  kill "$QEMU_PID" 2>/dev/null || true
  wait "$QEMU_PID" 2>/dev/null || true
}
trap cleanup EXIT
sleep 1

set +e
timeout 45s gdb-multiarch -q -x "$WORK/gdb-kernel.gdb" \
  > "$OUT/run1.raw.log" 2>&1
gdb_rc=$?
set -e
cleanup
trap - EXIT

{
  echo '$ gdb-multiarch -q -x gdb-kernel.gdb'
  cat "$OUT/run1.raw.log"
} > "$OUT/run1.log"
echo "gdb_rc=$gdb_rc" >> "$OUT/run1.log"

if [ "$gdb_rc" -ne 0 ]; then
  echo "GDB session failed: rc=$gdb_rc" >&2
  exit 1
fi
for check in 0 1 2 3 4 5 6 7 8 9; do
  grep -q "=== CHECK $check:" "$OUT/run1.log"
done
if grep -qE 'Cannot access memory|No symbol|Attempt to use a type|Error in tested' "$OUT/run1.log"; then
  echo "GDB log contains an inspection error" >&2
  exit 1
fi

{
  echo "=== upstream diff after experiment ==="
  git -C "$XV6_REF" diff --exit-code || true
} > "$OUT/upstream-after.diff"

python3 "$WORK/verify_results.py" "$OUT" | tee "$OUT/verification.log"
