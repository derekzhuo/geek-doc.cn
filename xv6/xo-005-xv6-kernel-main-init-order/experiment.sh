#!/usr/bin/env bash
set -euo pipefail

XV6_REF=/opt/xv6
WORK=/work/xo005
OUT=/out
EXPECTED=fa2ddcb7ca87a77af579380a6eafd5aff163b44f
QEMU_COMMON=(qemu-system-riscv64 -machine virt -bios none -m 128M -smp 1)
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

start_qemu() {
  local dir="$1" port="$2" serial="$3" qemu_log="$4"
  (
    cd "$dir"
    "${QEMU_COMMON[@]}" -kernel kernel/kernel -display none \
      -serial "file:$serial" -monitor none -S -gdb "tcp::$port" \
      "${QEMU_DISK[@]}" > "$qemu_log" 2>&1 &
    echo $! > /tmp/xo005-qemu.pid
  )
  sleep 1
  QEMU_PID=$(cat /tmp/xo005-qemu.pid)
}

prepare_source() {
  local name="$1" dir="/tmp/xv6-xo005-$1"
  rm -rf "$dir"
  cp -a "$XV6_REF" "$dir"
  echo "$dir"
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
  echo "=== source hashes ==="
  sha256sum kernel/main.c kernel/vm.c kernel/kalloc.c kernel/proc.c kernel/trap.c kernel/plic.c
  echo "=== NCPU ==="
  grep -n '^#define NCPU' kernel/param.h
} > "$OUT/environment.log"
echo "$ACTUAL" > "$OUT/commit.txt"

{
  echo '===== kernel/main.c ====='
  nl -ba kernel/main.c
  echo '===== kernel/vm.c: kvmmake/kvminit ====='
  nl -ba kernel/vm.c | sed -n '20,84p'
  echo '===== kernel/kalloc.c: kinit/kalloc ====='
  nl -ba kernel/kalloc.c | sed -n '21,81p'
  echo '===== kernel/proc.c: proc_mapstacks/procinit ====='
  nl -ba kernel/proc.c | sed -n '30,59p'
} > "$OUT/dependency-source.txt"

BASE=$(prepare_source baseline)
cd "$BASE"
make clean >/dev/null
make -j2 kernel/kernel fs.img > "$OUT/baseline-build.log" 2>&1
cp kernel/main.c "$OUT/baseline-main.c"
riscv64-unknown-elf-nm -n kernel/kernel \
  | grep -E ' (main|kinit|kalloc|kvminit|kvminithart|procinit|trapinit|trapinithart|plicinit|plicinithart|binit|iinit|fileinit|virtio_disk_init|userinit|scheduler|kvmmake)$' \
  > "$OUT/baseline-symbols.txt"

start_qemu "$BASE" 33441 "$OUT/init-order-serial.log" "$OUT/init-order-qemu.log"
set +e
timeout 30s gdb-multiarch -q -x "$WORK/init-order.gdb" \
  > "$OUT/init-order.raw.log" 2>&1
trace_rc=$?
set -e
stop_qemu
[ "$trace_rc" -eq 0 ]
grep -q 'INIT scheduler' "$OUT/init-order.raw.log"
{
  echo '$ gdb-multiarch -q -x init-order.gdb'
  cat "$OUT/init-order.raw.log"
} > "$OUT/init-order.log"

set +e
( sleep 5; printf 'ls\n'; sleep 3 ) | timeout 14s \
  "${QEMU_COMMON[@]}" -kernel kernel/kernel -nographic \
  "${QEMU_DISK[@]}" > "$OUT/baseline-boot.raw.log" 2>&1
baseline_rc=$?
set -e
echo "$baseline_rc" > "$OUT/baseline-boot.rc"
{
  echo '$ qemu-system-riscv64 -machine virt -bios none -kernel kernel/kernel -nographic [disk options]'
  cat "$OUT/baseline-boot.raw.log"
  echo "timeout_rc=$baseline_rc"
} > "$OUT/baseline-boot.log"

FAIL=$(prepare_source failure)
cd "$FAIL"
git apply --check "$WORK/0001-move-kvminit-before-kinit.patch"
git apply "$WORK/0001-move-kvminit-before-kinit.patch"
git diff -- kernel/main.c > "$OUT/reordered-main.diff"
cp kernel/main.c "$OUT/reordered-main.c"
make clean >/dev/null
make -j2 kernel/kernel fs.img > "$OUT/failure-build.log" 2>&1
riscv64-unknown-elf-nm -n kernel/kernel \
  | grep -E ' (main|kinit|kalloc|kvminit|kvminithart|kvmmake|memset)$' \
  > "$OUT/failure-symbols.txt"

start_qemu "$FAIL" 33442 "$OUT/failure-state-serial.log" "$OUT/failure-state-qemu.log"
set +e
timeout 30s gdb-multiarch -q -x "$WORK/failure-state.gdb" \
  > "$OUT/failure-state.raw.log" 2>&1
failure_gdb_rc=$?
set -e
stop_qemu
[ "$failure_gdb_rc" -eq 0 ]
grep -q 'AFTER first kalloc' "$OUT/failure-state.raw.log"
{
  echo '$ gdb-multiarch -q -x failure-state.gdb'
  cat "$OUT/failure-state.raw.log"
} > "$OUT/failure-state.log"

set +e
timeout 8s "${QEMU_COMMON[@]}" -kernel kernel/kernel \
  -nographic "${QEMU_DISK[@]}" > "$OUT/failure-boot.raw.log" 2>&1
failure_rc=$?
set -e
echo "$failure_rc" > "$OUT/failure-boot.rc"
{
  echo '$ qemu-system-riscv64 -machine virt -bios none -kernel kernel/kernel -nographic [disk options]'
  cat "$OUT/failure-boot.raw.log"
  echo "timeout_rc=$failure_rc"
} > "$OUT/failure-boot.log"

set +e
timeout 1s "${QEMU_COMMON[@]}" -kernel kernel/kernel \
  -display none -serial file:/tmp/xo005-failure-int-serial.log -monitor none \
  "${QEMU_DISK[@]}" -d int -D /tmp/xo005-failure-int-full.log \
  > "$OUT/failure-int-qemu.log" 2>&1
int_rc=$?
set -e
echo "$int_rc" > "$OUT/failure-int.rc"
wc -l /tmp/xo005-failure-int-full.log > "$OUT/failure-int-count.txt"
head -n 3 /tmp/xo005-failure-int-full.log > "$OUT/failure-qemu-int-excerpt.log"
tail -n 1 /tmp/xo005-failure-int-full.log > "$OUT/failure-qemu-int-last.log"
fault_pc=$(sed -n '1s/.*epc:\(0x[0-9a-fA-F]*\).*/\1/p' "$OUT/failure-qemu-int-excerpt.log")
[ -n "$fault_pc" ]
{
  echo "fault_pc=$fault_pc"
  riscv64-unknown-elf-addr2line -f -C -e kernel/kernel "$fault_pc"
} > "$OUT/failure-fault-address.log"
riscv64-unknown-elf-objdump -d kernel/kernel --disassemble=memset \
  > "$OUT/failure-memset-disassembly.txt"
rm -f /tmp/xo005-failure-int-full.log

cd "$XV6_REF"
git diff --exit-code > "$OUT/upstream-after.diff"
git status --porcelain > "$OUT/upstream-status-after.txt"
[ ! -s "$OUT/upstream-after.diff" ]
[ ! -s "$OUT/upstream-status-after.txt" ]
rm -rf "$BASE" "$FAIL"

python3 "$WORK/verify_results.py" "$OUT" | tee "$OUT/verification.log"
