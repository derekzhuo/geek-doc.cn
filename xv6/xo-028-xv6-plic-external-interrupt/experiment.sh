#!/usr/bin/env bash
set -euo pipefail

PKG="${PKG:-/pkg}"
OUT="${OUT:-/results}"
SRC="${SRC:-/tmp/xv6-xo028}"
COMMIT_EXPECTED="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
SER_PREFIX="${SER_PREFIX:-/tmp/xo028-ser}"
TRAP_INSTR=/tmp/xo028-trap-instr.c

mkdir -p "$OUT"

opt_before_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo028-opt-before.diff || opt_before_diff_exit=$?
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

git apply --check "$PKG/xv6-plicstat.patch"
git apply "$PKG/xv6-plicstat.patch"
cp "$PKG/plicprobe.c" user/plicprobe.c

make clean >/dev/null
if ! make -j2 kernel/kernel fs.img >/tmp/xo028-build.log 2>&1; then
  tail -n 80 /tmp/xo028-build.log >&2
  echo "[xo028] build failed" >&2
  exit 1
fi
test -f kernel/kernel
test -f fs.img

{
  echo "commit=$(git rev-parse HEAD)"
  echo "patch_sha256=$(sha256sum "$PKG/xv6-plicstat.patch" | awk '{print $1}')"
  echo "plicprobe_c_sha256=$(sha256sum user/plicprobe.c | awk '{print $1}')"
  echo "--- git diff --stat (instrumented) ---"
  git diff --stat
  echo "--- kernel/plic.c ---"
  cat kernel/plic.c
  echo "--- kernel/trap.c: devintr() external branch ---"
  grep -n "devintr_ext_cnt\|devintr_uart_cnt\|devintr_virtio_cnt" -B2 -A3 kernel/trap.c | head -40
  echo "--- kernel/virtio_disk.c: virtio_disk_intr() ---"
  sed -n '/^virtio_disk_intr()/,/^}/p' kernel/virtio_disk.c | head -12
  echo "--- kernel/sysproc.c: sys_plicstat() ---"
  sed -n '/^sys_plicstat(void)/,/^}/p' kernel/sysproc.c
  echo "--- kernel/syscall.h tail ---"
  tail -n 3 kernel/syscall.h
  echo "--- user/usys.pl tail ---"
  tail -n 4 user/usys.pl
  echo "--- user/user.h plicstat ---"
  grep -n "plicstat" user/user.h
  echo "--- Makefile _plicprobe ---"
  grep -n "_plicprobe" Makefile
} >"$OUT/source-snapshot.txt"

python3 "$PKG/qemu_driver.py" \
  --xv6-dir "$SRC" \
  --log "$OUT/run1.log" \
  --serial-prefix "$SER_PREFIX"

ERR="$OUT/run1.qemu.err"
if [ -f "$ERR" ]; then
  if [ -s "$ERR" ] && ! grep -vE '^qemu-system-riscv64: terminating on signal 15 from pid [0-9]+ \(python3\)$' "$ERR" | grep -q .; then
    rm -f "$ERR"
  fi
fi
grep '^XO028_CNT ' "$OUT/run1.log" >"$OUT/plicstat.log"
test "$(wc -l <"$OUT/plicstat.log")" -eq 22

make clean >/dev/null 2>&1 || true
git checkout -- .
rm -f user/plicprobe.c
rm -f "$SER_PREFIX.in" "$SER_PREFIX.out"

src_after_diff_exit=0
git diff --exit-code >"$OUT/upstream-after.diff" || src_after_diff_exit=$?
src_after_status_empty=0
test -z "$(git status --porcelain)" && src_after_status_empty=1
test "$src_after_diff_exit" -eq 0
test "$src_after_status_empty" -eq 1

opt_after_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo028-opt-after.diff || opt_after_diff_exit=$?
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
echo "[xo028] experiment complete"
