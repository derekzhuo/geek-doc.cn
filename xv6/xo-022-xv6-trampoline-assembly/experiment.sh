#!/usr/bin/env bash
set -euo pipefail

PKG="${PKG:-/pkg}"
OUT="${OUT:-/results}"
SRC="${SRC:-/tmp/xv6-xo022}"
SER="${SER:-/tmp/xo022-ser}"
COMMIT_EXPECTED="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"

mkdir -p "$OUT"

opt_before_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo022-opt-before.diff || opt_before_diff_exit=$?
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
if ! make -j2 CPUS=1 kernel/kernel fs.img >/tmp/xo022-build.log 2>&1; then
  tail -n 80 /tmp/xo022-build.log >&2
  echo "[xo022] build failed" >&2
  exit 1
fi
test -f kernel/kernel
test -f fs.img

riscv64-unknown-elf-nm -n kernel/kernel \
  | grep -E ' (trampoline|uservec|userret|kernelvec|usertrap|prepare_return|kerneltrap|scheduler|stack0)$' \
  >"$OUT/kernel-symbols.txt"

TRAMP_HEX=$(awk '$3=="trampoline"{print $1}' "$OUT/kernel-symbols.txt")
USERRET_HEX=$(awk '$3=="userret"{print $1}' "$OUT/kernel-symbols.txt")
test -n "$TRAMP_HEX"
test -n "$USERRET_HEX"
TRAMP_START="0x$TRAMP_HEX"
TRAMP_STOP=$(printf '0x%x' $((16#$USERRET_HEX + 0x88)))
riscv64-unknown-elf-objdump -d kernel/kernel \
  --start-address="$TRAMP_START" --stop-address="$TRAMP_STOP" \
  >"$OUT/trampoline-disassembly.txt"
for m in 'csrw\tsscratch,a0' 'csrw\tsatp,t1' 'csrw\tsatp,a0' 'sret'; do
  grep -qP "$m" "$OUT/trampoline-disassembly.txt"
done

{
  echo "===== kernel/trampoline.S ====="
  nl -ba kernel/trampoline.S | sed -n '14,160p'
  echo "===== kernel/kernelvec.S ====="
  nl -ba kernel/kernelvec.S
  echo "===== kernel/trap.c: usertrap / prepare_return ====="
  nl -ba kernel/trap.c | sed -n '34,135p'
  echo "===== kernel/proc.h: struct trapframe ====="
  nl -ba kernel/proc.h | sed -n '41,90p'
  echo "===== kernel/memlayout.h: TRAMPOLINE / TRAPFRAME / KSTACK ====="
  nl -ba kernel/memlayout.h | sed -n '45,66p'
} >"$OUT/source-snapshot.txt"

rm -f "$SER.in" "$SER.out"
mkfifo "$SER.in" "$SER.out"
cat "$SER.out" >"$OUT/serial-run1.log" &
CAT_PID=$!
qemu-system-riscv64 \
  -machine virt -bios none -kernel kernel/kernel -m 128M \
  -smp 1 -display none -serial "pipe:$SER" -monitor none \
  -global virtio-mmio.force-legacy=false \
  -drive file=fs.img,if=none,format=raw,id=x0 \
  -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0 \
  -s >"$OUT/qemu-run1.log" 2>&1 &
QEMU_PID=$!

cleanup_session() {
  kill "$QEMU_PID" "$CAT_PID" 2>/dev/null || true
  wait "$QEMU_PID" 2>/dev/null || true
  wait "$CAT_PID" 2>/dev/null || true
}
trap cleanup_session EXIT

ready=0
for i in $(seq 1 200); do
  if grep -q '^\$ ' "$OUT/serial-run1.log" 2>/dev/null; then ready=1; break; fi
  sleep 0.1
done
if [ "$ready" -ne 1 ]; then
  echo "[xo022] shell prompt did not appear" >&2
  exit 1
fi

sed -e "s#@SER@#$SER#g" "$PKG/gdb-trampoline.gdb" >/tmp/xo022.gdb

set +e
timeout 90s gdb-multiarch -q -x /tmp/xo022.gdb >"$OUT/run1.raw.log" 2>&1
gdb_rc=$?
set -e

# after detach the guest resumes: let sh finish reading the line and run ls
for i in $(seq 1 80); do
  if [ "$(grep -c '^\$ ' "$OUT/serial-run1.log" 2>/dev/null || true)" -ge 2 ]; then break; fi
  sleep 0.1
done
sleep 0.3
cleanup_session
trap - EXIT

{
  echo '$ gdb-multiarch -q -x gdb-trampoline.gdb'
  cat "$OUT/run1.raw.log"
  echo "gdb_rc=$gdb_rc"
} >"$OUT/run1.log"
rm -f "$OUT/run1.raw.log"
if [ -f "$OUT/qemu-run1.log" ]; then
  if ! grep -vE '^qemu-system-riscv64: terminating on signal 15 from pid [0-9]+ \(bash\)$' "$OUT/qemu-run1.log" | grep -q .; then
    rm -f "$OUT/qemu-run1.log"
  else
    mv "$OUT/qemu-run1.log" "$OUT/run1.qemu.err"
  fi
fi

if [ "$gdb_rc" -ne 0 ]; then
  echo "[xo022] gdb failed rc=$gdb_rc" >&2
  exit 1
fi
for i in $(seq 0 8); do
  grep -q "=== CHECK $i:" "$OUT/run1.log"
done
if grep -qE 'Cannot access memory|No symbol|Attempt to use a type|Error in tested' "$OUT/run1.log"; then
  echo "[xo022] run1.log contains gdb inspection error" >&2
  exit 1
fi
test "$(grep -c '^\$ ' "$OUT/serial-run1.log")" -ge 2
grep -q 'README' "$OUT/serial-run1.log"

make clean >/dev/null 2>&1 || true
rm -f "$SER.in" "$SER.out"

src_after_diff_exit=0
git diff --exit-code >"$OUT/upstream-after.diff" || src_after_diff_exit=$?
src_after_status_empty=0
test -z "$(git status --porcelain)" && src_after_status_empty=1
test "$src_after_diff_exit" -eq 0
test "$src_after_status_empty" -eq 1

opt_after_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo022-opt-after.diff || opt_after_diff_exit=$?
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
echo "[xo022] experiment complete"
