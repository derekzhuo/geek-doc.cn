#!/usr/bin/env bash
set -euo pipefail

PKG="${PKG:-/pkg}"
OUT="${OUT:-/results}"
SRC="${SRC:-/tmp/xv6-xo029}"
SER="${SER:-/tmp/xo029-ser}"
COMMIT_EXPECTED="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"

mkdir -p "$OUT"

opt_before_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo029-opt-before.diff || opt_before_diff_exit=$?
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

git apply --check "$PKG/xv6-ecallprobe.patch"
git apply "$PKG/xv6-ecallprobe.patch"
cp "$PKG/ecallprobe.c" user/ecallprobe.c

make clean >/dev/null
if ! make -j2 kernel/kernel fs.img >/tmp/xo029-build.log 2>&1; then
  tail -n 80 /tmp/xo029-build.log >&2
  echo "[xo029] build failed" >&2
  exit 1
fi
test -x user/_ecallprobe
test -f kernel/kernel
test -f fs.img

ecall_addr() {
  riscv64-unknown-elf-objdump -d --disassemble="$1" user/_ecallprobe \
    | awk '$3=="ecall" {print $1; exit}' | tr -d ':'
}
GETPID_ECALL="0x$(ecall_addr getpid)"
WRITE_ECALL="0x$(ecall_addr write)"
OPEN_ECALL="0x$(ecall_addr open)"
CLOSE_ECALL="0x$(ecall_addr close)"
for a in "$GETPID_ECALL" "$WRITE_ECALL" "$OPEN_ECALL" "$CLOSE_ECALL"; do
  test "$a" != "0x"
done

sed -e "s/@GETPID@/$GETPID_ECALL/g" \
    -e "s/@WRITE@/$WRITE_ECALL/g" \
    -e "s/@OPEN@/$OPEN_ECALL/g" \
    -e "s/@CLOSE@/$CLOSE_ECALL/g" \
    -e "s#@SER@#$SER#g" \
    "$PKG/gdb-ecall.gdb" >/tmp/xo029.gdb

{
  echo "commit=$(git rev-parse HEAD)"
  echo "patch_sha256=$(sha256sum "$PKG/xv6-ecallprobe.patch" | awk '{print $1}')"
  echo "ecallprobe_c_sha256=$(sha256sum user/ecallprobe.c | awk '{print $1}')"
  echo "getpid_ecall=$GETPID_ECALL"
  echo "write_ecall=$WRITE_ECALL"
  echo "open_ecall=$OPEN_ECALL"
  echo "close_ecall=$CLOSE_ECALL"
  echo "--- git diff -- Makefile ---"
  git diff -- Makefile
  echo "--- gdb script ---"
  cat /tmp/xo029.gdb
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
for i in $(seq 1 150); do
  if grep -q '^\$ ' "$OUT/serial-run1.log" 2>/dev/null; then ready=1; break; fi
  sleep 0.1
done
if [ "$ready" -ne 1 ]; then
  echo "[xo029] shell prompt did not appear" >&2
  exit 1
fi

set +e
timeout 60s gdb-multiarch -q -x /tmp/xo029.gdb >"$OUT/run1.raw.log" 2>&1
gdb_rc=$?
set -e
sleep 1
cleanup_session
trap - EXIT

{
  echo '$ gdb-multiarch -q -x gdb-ecall.gdb'
  cat "$OUT/run1.raw.log"
  echo "gdb_rc=$gdb_rc"
} >"$OUT/run1.log"
rm -f "$OUT/run1.raw.log"
if [ -f "$OUT/qemu-run1.log" ]; then
  if ! grep -vE '^qemu-system-riscv64: terminating on signal 15 from pid [0-9]+ \(bash\)$' "$OUT/qemu-run1.log" | grep -q .; then
    rm -f "$OUT/qemu-run1.log"
  else
    mv "$OUT/qemu-run1.log" "$OUT/run1.qemu.log"
  fi
fi

if [ "$gdb_rc" -ne 0 ]; then
  echo "[xo029] gdb failed rc=$gdb_rc" >&2
  exit 1
fi
for i in $(seq 0 12); do
  grep -q "=== CHECK $i:" "$OUT/run1.log"
done
if grep -qE 'Cannot access memory|No symbol|Attempt to use a type|Error in tested' "$OUT/run1.log"; then
  echo "[xo029] run1.log contains gdb inspection error" >&2
  exit 1
fi
grep -q '^XO029$' "$OUT/serial-run1.log"

make clean >/dev/null 2>&1 || true
git checkout -- .
rm -f user/ecallprobe.c
rm -f "$SER.in" "$SER.out"

src_after_diff_exit=0
git diff --exit-code >"$OUT/upstream-after.diff" || src_after_diff_exit=$?
src_after_status_empty=0
test -z "$(git status --porcelain)" && src_after_status_empty=1
test "$src_after_diff_exit" -eq 0
test "$src_after_status_empty" -eq 1

opt_after_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo029-opt-after.diff || opt_after_diff_exit=$?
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
echo "[xo029] experiment complete"
