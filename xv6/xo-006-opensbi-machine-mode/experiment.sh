#!/usr/bin/env bash
set -euo pipefail

XV6_REF=/opt/xv6
WORK=/work/xo006
OUT=/out
EXPECTED=fa2ddcb7ca87a77af579380a6eafd5aff163b44f
QEMU_BASE=(qemu-system-riscv64 -machine virt -bios default -m 256M -smp 1)
QEMU_DISK=(
  -global virtio-mmio.force-legacy=false
  -drive file=fs.img,if=none,format=raw,id=x0
  -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0
)
QEMU_PID=""

cleanup() {
  if [ -n "$QEMU_PID" ]; then
    kill "$QEMU_PID" 2>/dev/null || true
    wait "$QEMU_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT

stop_qemu() {
  cleanup
  QEMU_PID=""
}

start_qemu_paused() {
  local dir="$1" port="$2" serial="$3" qemu_log="$4"
  (
    cd "$dir"
    exec "${QEMU_BASE[@]}" -kernel kernel/kernel -display none \
      -serial "file:$serial" -monitor none -S -gdb "tcp::$port" \
      "${QEMU_DISK[@]}" > "$qemu_log" 2>&1
  ) &
  QEMU_PID=$!
  sleep 1
}

mkdir -p "$OUT"
cd "$XV6_REF"
ACTUAL=$(git rev-parse HEAD)
[ "$ACTUAL" = "$EXPECTED" ]
git diff --exit-code > "$OUT/upstream-before.diff"
git status --porcelain > "$OUT/upstream-status-before.txt"
[ ! -s "$OUT/upstream-status-before.txt" ]

{
  echo "=== date UTC ==="
  date -u '+%Y-%m-%dT%H:%M:%SZ'
  echo "=== source commit ==="
  echo "$ACTUAL"
  echo "=== versions ==="
  qemu-system-riscv64 --version | head -1
  riscv64-unknown-elf-gcc --version | head -1
  gdb-multiarch --version | head -1
  echo "=== container architecture ==="
  uname -srm
  echo "=== golden image lock ==="
  cat /opt/eda-golden-xv6.lock
} > "$OUT/environment.log"

{
  echo '$ grep -RIn --include="*.c" --include="*.h" --include="*.S" "sbi" kernel'
  if grep -RIn --include="*.c" --include="*.h" --include="*.S" "sbi" kernel; then
    :
  else
    echo "no SBI references in kernel/"
  fi
  echo
  echo '$ grep -RIn --include="*.c" --include="*.h" --include="*.S" --include="*.pl" -E "ecall|mret|sret" kernel user'
  grep -RIn --include="*.c" --include="*.h" --include="*.S" --include="*.pl" \
    -E "ecall|mret|sret" kernel user | head -80 || true
} > "$OUT/source-audit.log"

set +e
timeout 6s "${QEMU_BASE[@]}" -kernel "$XV6_REF/kernel/kernel" \
  -nographic "${QEMU_DISK[@]}" > "$OUT/default-bios-overlap.raw.log" 2>&1
overlap_rc=$?
set -e
{
  echo '$ qemu-system-riscv64 -machine virt -bios default -kernel kernel/kernel -m 256M -smp 1 -nographic [disk options]'
  cat "$OUT/default-bios-overlap.raw.log"
  echo "qemu_rc=$overlap_rc"
} > "$OUT/default-bios-overlap.log"

SRC=/tmp/xv6-xo006
rm -rf "$SRC"
cp -a "$XV6_REF" "$SRC"
cd "$SRC"
git apply --check "$WORK/0001-opensbi-smode-boot.patch"
git apply "$WORK/0001-opensbi-smode-boot.patch"
git diff -- kernel > "$OUT/opensbi-smode.diff"
make clean >/dev/null
make -j2 kernel/kernel fs.img > "$OUT/build.log" 2>&1

riscv64-unknown-elf-nm -n kernel/kernel \
  | grep -E ' (_entry|sbi_base|sbi_set_timer|start|sbi_report|main|clockintr|timerinit)$' \
  > "$OUT/kernel-symbols.txt"
{
  riscv64-unknown-elf-objdump -d kernel/kernel --disassemble=sbi_base
  riscv64-unknown-elf-objdump -d kernel/kernel --disassemble=sbi_set_timer
} > "$OUT/sbi-disassembly.txt"

set +e
( sleep 8; printf 'ls\n'; sleep 3 ) | timeout 20s \
  "${QEMU_BASE[@]}" -kernel kernel/kernel -nographic \
  "${QEMU_DISK[@]}" > "$OUT/opensbi-xv6-boot.raw.log" 2>&1
boot_rc=$?
set -e
LC_ALL=C tr -d '\000' < "$OUT/opensbi-xv6-boot.raw.log" \
  > "$OUT/opensbi-xv6-boot.clean.log"
{
  echo '$ qemu-system-riscv64 -machine virt -bios default -kernel kernel/kernel -m 256M -smp 1 -nographic [disk options]'
  cat "$OUT/opensbi-xv6-boot.clean.log"
  echo "timeout_rc=$boot_rc"
} > "$OUT/opensbi-xv6-boot.log"
[ "$boot_rc" -eq 124 ]

base_ecall=$(riscv64-unknown-elf-objdump -d kernel/kernel --disassemble=sbi_base \
  | awk '/ecall/{addr=$1; sub(/:/, "", addr); print "0x" addr; exit}')
timer_ecall=$(riscv64-unknown-elf-objdump -d kernel/kernel --disassemble=sbi_set_timer \
  | awk '/ecall/{addr=$1; sub(/:/, "", addr); print "0x" addr; exit}')
[ -n "$base_ecall" ]
[ -n "$timer_ecall" ]
echo "base_ecall=$base_ecall timer_ecall=$timer_ecall" >> "$OUT/kernel-symbols.txt"

sed -e "s|@BASE_ECALL@|$base_ecall|g" \
    -e "s|@TIMER_ECALL@|$timer_ecall|g" \
    "$WORK/sbi-trace.gdb.in" > /tmp/xo006-sbi-trace.gdb

start_qemu_paused "$SRC" 33446 "$OUT/sbi-trace-serial.log" "$OUT/sbi-trace-qemu.log"
set +e
timeout 40s gdb-multiarch -q kernel/kernel -x /tmp/xo006-sbi-trace.gdb \
  > "$OUT/sbi-calls.raw.log" 2>&1
gdb_rc=$?
set -e
stop_qemu
[ "$gdb_rc" -eq 0 ]
{
  echo '$ gdb-multiarch -q kernel/kernel -x sbi-trace.gdb'
  cat "$OUT/sbi-calls.raw.log"
} > "$OUT/sbi-calls.log"

cd "$XV6_REF"
git diff --exit-code > "$OUT/upstream-after.diff"
git status --porcelain > "$OUT/upstream-status-after.txt"
[ ! -s "$OUT/upstream-after.diff" ]
[ ! -s "$OUT/upstream-status-after.txt" ]
rm -rf "$SRC" /tmp/xo006-sbi-trace.gdb

python3 "$WORK/verify_results.py" "$OUT" | tee "$OUT/verification.log"
