#!/usr/bin/env bash
set -euo pipefail

PKG="${PKG:-/pkg}"
OUT="${OUT:-/results}"
SRC="${SRC:-/tmp/xv6-xo033}"
SER1="${SER1:-/tmp/xo033-ser1}"
SER2="${SER2:-/tmp/xo033-ser2}"
COMMIT_EXPECTED="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"

mkdir -p "$OUT"

opt_before_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo033-opt-before.diff || opt_before_diff_exit=$?
opt_before_status_empty=0
test -z "$(git -C /opt/xv6 status --porcelain)" && opt_before_status_empty=1

rm -rf "$SRC"
cp -a /opt/xv6 "$SRC"
cd "$SRC"

test "$(git rev-parse HEAD)" = "$COMMIT_EXPECTED"

src_before_diff_exit=0
git diff --exit-code >"$OUT/upstream-before.diff" || src_before_diff_exit=$?
src_before_status_empty=0
test -z "$(git status --porcelain)" && src_before_status_empty=1
test "$src_before_diff_exit" -eq 0
test "$src_before_status_empty" -eq 1

make clean >/dev/null
if ! make -j2 CPUS=1 kernel/kernel fs.img >/tmp/xo033-build.log 2>&1; then
  tail -n 80 /tmp/xo033-build.log >&2
  echo "[xo033] build failed" >&2
  exit 1
fi
test -f kernel/kernel
test -f fs.img

riscv64-unknown-elf-nm -n kernel/kernel \
  | grep -E ' (swtch|scheduler|sched|yield|sleep|wakeup|forkret|fork|usertrap|prepare_return|trapinithart|stack0|cpus|proc|initproc|userinit)$' \
  >"$OUT/kernel-symbols.txt"

SWTCH_HEX=$(awk '$3=="swtch"{print $1}' "$OUT/kernel-symbols.txt")
test -n "$SWTCH_HEX"
SWTCH_START="0x$SWTCH_HEX"
SWTCH_STOP=$(printf '0x%x' $((16#$SWTCH_HEX + 0x6a)))
riscv64-unknown-elf-objdump -d kernel/kernel \
  --start-address="$SWTCH_START" --stop-address="$SWTCH_STOP" \
  >"$OUT/swtch-disassembly.txt"
for m in 'sd\tra,0\(a0\)' 'sd\tsp,8\(a0\)' 'sd\ts11,104\(a0\)' 'ld\tra,0\(a1\)' 'ld\ts11,104\(a1\)' 'ret'; do
  grep -qP "$m" "$OUT/swtch-disassembly.txt"
done

{
  echo "===== scheduler ====="
  riscv64-unknown-elf-objdump -d --disassemble=scheduler kernel/kernel
  echo "===== sched ====="
  riscv64-unknown-elf-objdump -d --disassemble=sched kernel/kernel
  echo "===== yield ====="
  riscv64-unknown-elf-objdump -d --disassemble=yield kernel/kernel
  echo "===== sleep ====="
  riscv64-unknown-elf-objdump -d --disassemble=sleep kernel/kernel
  echo "===== forkret ====="
  riscv64-unknown-elf-objdump -d --disassemble=forkret kernel/kernel
} >"$OUT/callers-disassembly.txt"

{
  echo "===== kernel/swtch.S ====="
  nl -ba kernel/swtch.S
  echo "===== kernel/proc.h: struct context / struct cpu / struct proc ====="
  nl -ba kernel/proc.h | sed -n '1,30p;88,105p'
  echo "===== kernel/proc.c: allocproc context init ====="
  nl -ba kernel/proc.c | sed -n '109,150p'
  echo "===== kernel/proc.c: kexit ====="
  nl -ba kernel/proc.c | sed -n '322,366p'
  echo "===== kernel/proc.c: scheduler / sched / yield ====="
  nl -ba kernel/proc.c | sed -n '428,509p'
  echo "===== kernel/proc.c: forkret ====="
  nl -ba kernel/proc.c | sed -n '510,544p'
  echo "===== kernel/proc.c: sleep ====="
  nl -ba kernel/proc.c | sed -n '561,573p'
  echo "===== kernel/defs.h: swtch prototype ====="
  nl -ba kernel/defs.h | sed -n '107,108p'
} >"$OUT/source-snapshot.txt"

# ---------------------------------------------------------------- session 1: 4 checkpoints per switch
rm -f "$SER1.in" "$SER1.out"
mkfifo "$SER1.in" "$SER1.out"
cat "$SER1.out" >"$OUT/serial-run1.log" &
CAT1=$!
qemu-system-riscv64 \
  -machine virt -bios none -kernel kernel/kernel -m 128M \
  -smp 1 -display none -serial "pipe:$SER1" -monitor none \
  -global virtio-mmio.force-legacy=false \
  -drive file=fs.img,if=none,format=raw,id=x0 \
  -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0 \
  -s >"$OUT/run1.qemu.err" 2>&1 &
Q1=$!
ready=0
for i in $(seq 1 200); do
  if grep -q '^\$ ' "$OUT/serial-run1.log" 2>/dev/null; then ready=1; break; fi
  sleep 0.1
done
if [ "$ready" -ne 1 ]; then
  kill "$Q1" "$CAT1" 2>/dev/null || true
  echo "[xo033] run1 shell prompt did not appear" >&2
  exit 1
fi

( timeout 60s gdb-multiarch -q -batch -x "$PKG/gdb-swtch.gdb" >"$OUT/run1.raw.log" 2>&1 ) &
G1=$!
sleep 1.2
printf 'ls\n' >"$SER1.in"
set +e
wait "$G1"
gdb1_rc=$?
set -e

for i in $(seq 1 100); do
  if [ "$(grep -c '^\$ ' "$OUT/serial-run1.log" 2>/dev/null || true)" -ge 2 ]; then break; fi
  sleep 0.1
done
sleep 0.2
kill "$Q1" "$CAT1" 2>/dev/null || true
wait "$Q1" 2>/dev/null || true
wait "$CAT1" 2>/dev/null || true
rm -f "$SER1.in" "$SER1.out"

{
  echo '$ gdb-multiarch -q -batch -x gdb-swtch.gdb'
  cat "$OUT/run1.raw.log"
  echo "gdb_rc=$gdb1_rc"
} >"$OUT/run1.log"
rm -f "$OUT/run1.raw.log"
if [ -f "$OUT/run1.qemu.err" ]; then
  if ! grep -vE '^qemu-system-riscv64: terminating on signal 15 from pid [0-9]+ \(bash\)$' "$OUT/run1.qemu.err" | grep -q .; then
    rm -f "$OUT/run1.qemu.err"
  else
    mv "$OUT/run1.qemu.err" "$OUT/run1.qemu-real.err"
  fi
fi

if [ "$gdb1_rc" -ne 0 ]; then
  echo "[xo033] run1 gdb failed rc=$gdb1_rc" >&2
  exit 1
fi
grep -q '=== CAPTURE DONE ===' "$OUT/run1.log"
grep -q 'old_state=5' "$OUT/run1.log"
if grep -qE 'Cannot access memory|No symbol|Attempt to use a type|Error in tested|Python Exception' "$OUT/run1.log"; then
  echo "[xo033] run1.log contains gdb inspection error" >&2
  exit 1
fi
test "$(grep -c '^\$ ' "$OUT/serial-run1.log")" -ge 2
grep -q 'README' "$OUT/serial-run1.log"

# ---------------------------------------------------------------- session 2: 29-instruction single step of first swtch
rm -f "$SER2.in" "$SER2.out"
mkfifo "$SER2.in" "$SER2.out"
cat "$SER2.out" >"$OUT/serial-run2.log" &
CAT2=$!
qemu-system-riscv64 \
  -machine virt -bios none -kernel kernel/kernel -m 128M \
  -smp 1 -display none -serial "pipe:$SER2" -monitor none \
  -global virtio-mmio.force-legacy=false \
  -drive file=fs.img,if=none,format=raw,id=x0 \
  -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0 \
  -s >"$OUT/run2.qemu.err" 2>&1 &
Q2=$!
ready=0
for i in $(seq 1 200); do
  if grep -q '^\$ ' "$OUT/serial-run2.log" 2>/dev/null; then ready=1; break; fi
  sleep 0.1
done
if [ "$ready" -ne 1 ]; then
  kill "$Q2" "$CAT2" 2>/dev/null || true
  echo "[xo033] run2 shell prompt did not appear" >&2
  exit 1
fi

( timeout 40s gdb-multiarch -q -batch -x "$PKG/gdb-swtch-step.gdb" >"$OUT/run2.raw.log" 2>&1 ) &
G2=$!
sleep 1.2
printf 'ls\n' >"$SER2.in"
set +e
wait "$G2"
gdb2_rc=$?
set -e

for i in $(seq 1 100); do
  if [ "$(grep -c '^\$ ' "$OUT/serial-run2.log" 2>/dev/null || true)" -ge 2 ]; then break; fi
  sleep 0.1
done
sleep 0.2
kill "$Q2" "$CAT2" 2>/dev/null || true
wait "$Q2" 2>/dev/null || true
wait "$CAT2" 2>/dev/null || true
rm -f "$SER2.in" "$SER2.out"

{
  echo '$ gdb-multiarch -q -batch -x gdb-swtch-step.gdb'
  cat "$OUT/run2.raw.log"
  echo "gdb_rc=$gdb2_rc"
} >"$OUT/run2.log"
rm -f "$OUT/run2.raw.log"
if [ -f "$OUT/run2.qemu.err" ]; then
  if ! grep -vE '^qemu-system-riscv64: terminating on signal 15 from pid [0-9]+ \(bash\)$' "$OUT/run2.qemu.err" | grep -q .; then
    rm -f "$OUT/run2.qemu.err"
  else
    mv "$OUT/run2.qemu.err" "$OUT/run2.qemu-real.err"
  fi
fi

if [ "$gdb2_rc" -ne 0 ]; then
  echo "[xo033] run2 gdb failed rc=$gdb2_rc" >&2
  exit 1
fi
grep -q '=== STEP DONE ===' "$OUT/run2.log"
if grep -qE 'Cannot access memory|No symbol|Attempt to use a type|Error in tested|Python Exception' "$OUT/run2.log"; then
  echo "[xo033] run2.log contains gdb inspection error" >&2
  exit 1
fi
test "$(grep -c '^\$ ' "$OUT/serial-run2.log")" -ge 2
grep -q 'README' "$OUT/serial-run2.log"

# ---------------------------------------------------------------- restore checks
make clean >/dev/null 2>&1 || true

src_after_diff_exit=0
git diff --exit-code >"$OUT/upstream-after.diff" || src_after_diff_exit=$?
src_after_status_empty=0
test -z "$(git status --porcelain)" && src_after_status_empty=1
test "$src_after_diff_exit" -eq 0
test "$src_after_status_empty" -eq 1

opt_after_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo033-opt-after.diff || opt_after_diff_exit=$?
opt_after_status_empty=0
test -z "$(git -C /opt/xv6 status --porcelain)" && opt_after_status_empty=1

cat >"$OUT/restore-check.txt" <<RE
commit=$COMMIT_EXPECTED
opt_before_diff_exit=$opt_before_diff_exit
opt_before_status_empty=$opt_before_status_empty
opt_after_diff_exit=$opt_after_diff_exit
opt_after_status_empty=$opt_after_status_empty
src_before_diff_exit=$src_before_diff_exit
src_before_status_empty=$src_before_status_empty
src_after_diff_exit=$src_after_diff_exit
src_after_status_empty=$src_after_status_empty
RE
test "$opt_before_diff_exit" -eq 0
test "$opt_before_status_empty" -eq 1
test "$opt_after_diff_exit" -eq 0
test "$opt_after_status_empty" -eq 1

git rev-parse HEAD >"$OUT/commit.txt"
echo "[xo033] experiment complete"
