#!/usr/bin/env bash
set -euo pipefail

XV6_REF=/opt/xv6
XV6=/tmp/xv6-xo021
OUT=/out
WORK=/work/xo021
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
  echo "machine virt, -bios none, -m 128M, -smp 1, -display none, -monitor none, virtio-mmio legacy=false, gdbstub -s; serial path per run listed below"
  echo "=== source hashes ==="
  sha256sum kernel/trampoline.S kernel/trap.c kernel/proc.h kernel/proc.c kernel/riscv.h kernel/kernelvec.S
} > "$OUT/environment.log"

git -C "$XV6_REF" rev-parse HEAD > "$OUT/commit.txt"
git -C "$XV6_REF" diff --exit-code > "$OUT/upstream-before.diff" || true

make clean > "$OUT/build.log" 2>&1
make -j2 CPUS=1 kernel/kernel fs.img >> "$OUT/build.log" 2>&1

riscv64-unknown-elf-nm -n kernel/kernel \
  | grep -E ' (trampoline|uservec|userret|usertrap|prepare_return|kernelvec|kvminithart|syscall)$' \
  > "$OUT/kernel-symbols.txt"
riscv64-unknown-elf-objdump -d kernel/kernel \
  --start-address=0x80006000 --stop-address=0x80007000 \
  > "$OUT/trampoline-page.dis"
{
  echo '===== kernel/trampoline.S ====='
  nl -ba kernel/trampoline.S
  echo '===== kernel/trap.c: usertrap + prepare_return ====='
  nl -ba kernel/trap.c | sed -n '32,132p'
  echo '===== kernel/proc.h: struct trapframe ====='
  nl -ba kernel/proc.h | sed -n '36,80p'
  echo '===== kernel/memlayout.h: TRAMPOLINE / TRAPFRAME ====='
  grep -n 'TRAMPOLINE\|TRAPFRAME' kernel/memlayout.h
} > "$OUT/source-snapshot.txt"

run_session() {
  local name="$1" gdbfile="$2" checks="$3"
  local SER="/tmp/xo021-serial-$name"
  rm -f "$SER.in" "$SER.out" "$OUT/$name.raw.log" "$OUT/$name.log" "$OUT/serial-$name.log"
  mkfifo "$SER.in" "$SER.out"
  cat "$SER.out" > "$OUT/serial-$name.log" &
  local CAT_PID=$!
  qemu-system-riscv64 \
    -machine virt -bios none -kernel kernel/kernel -m 128M \
    -smp 1 -display none -serial "pipe:$SER" -monitor none \
    -global virtio-mmio.force-legacy=false \
    -drive file=fs.img,if=none,format=raw,id=x0 \
    -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0 \
    -s > "$OUT/qemu-$name.log" 2>&1 &
  local QEMU_PID=$!
  cleanup_session() {
    kill "$QEMU_PID" "$CAT_PID" 2>/dev/null || true
    wait "$QEMU_PID" 2>/dev/null || true
    wait "$CAT_PID" 2>/dev/null || true
  }
  trap cleanup_session EXIT

  echo "=== QEMU command ($name) ===" >> "$OUT/environment.log"
  echo "qemu-system-riscv64 -machine virt -bios none -kernel kernel/kernel -m 128M -smp 1 -display none -serial pipe:$SER -monitor none -global virtio-mmio.force-legacy=false -drive file=fs.img,if=none,format=raw,id=x0 -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0 -s" >> "$OUT/environment.log"

  local ready=0
  for i in $(seq 1 150); do
    if grep -q '^\$ ' "$OUT/serial-$name.log" 2>/dev/null; then ready=1; break; fi
    sleep 0.1
  done
  if [ "$ready" -ne 1 ]; then
    echo "$name: shell prompt did not appear" >&2
    exit 1
  fi

  # gdb-trap.gdb / gdb-exec.gdb write to a fixed serial path per session
  sed "s#/tmp/xo021-serial.in#$SER.in#g" "$WORK/$gdbfile" > "/tmp/$name.gdb"
  set +e
  timeout 60s gdb-multiarch -q -x "/tmp/$name.gdb" \
    > "$OUT/$name.raw.log" 2>&1
  local gdb_rc=$?
  set -e
  sleep 1
  cleanup_session
  trap - EXIT

  {
    echo "\$ gdb-multiarch -q -x $gdbfile"
    cat "$OUT/$name.raw.log"
  } > "$OUT/$name.log"
  echo "gdb_rc=$gdb_rc" >> "$OUT/$name.log"

  if [ "$gdb_rc" -ne 0 ]; then
    echo "$name: GDB session failed: rc=$gdb_rc" >&2
    exit 1
  fi
  for check in $checks; do
    grep -q "=== CHECK $check:" "$OUT/$name.log"
  done
  if grep -qE 'Cannot access memory|No symbol|Attempt to use a type|Error in tested' "$OUT/$name.log"; then
    echo "$name: GDB log contains an inspection error" >&2
    exit 1
  fi
}

# run1: a read syscall round trip (uservec -> usertrap -> prepare_return -> userret -> sret)
run_session run1 gdb-trap.gdb "$(seq 0 24)"
# run2: an exec syscall round trip (non-zero a0 rescued via sscratch, epc replaced by exec)
run_session run2 gdb-exec.gdb "$(seq 0 8)"

git -C "$XV6_REF" diff --exit-code > "$OUT/upstream-after.diff" || true

python3 "$WORK/verify_results.py" "$OUT" | tee "$OUT/verification.log"
