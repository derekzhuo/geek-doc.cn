#!/usr/bin/env bash
set -euo pipefail

PKG="${PKG:-/pkg}"
OUT="${OUT:-/results}"
SRC="${SRC:-/tmp/xv6-xo026}"
COMMIT_EXPECTED="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
SER_PREFIX="${SER_PREFIX:-/tmp/xo026-ser}"

mkdir -p "$OUT"

opt_before_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo026-opt-before.diff || opt_before_diff_exit=$?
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

git apply --check "$PKG/xv6-uartcount.patch"
git apply "$PKG/xv6-uartcount.patch"
cp "$PKG/uartprobe.c" user/uartprobe.c

make clean >/dev/null
if ! make -j2 kernel/kernel fs.img >/tmp/xo026-build.log 2>&1; then
  tail -n 80 /tmp/xo026-build.log >&2
  echo "[xo026] build failed" >&2
  exit 1
fi
test -f kernel/kernel
test -f fs.img

{
  echo "commit=$(git rev-parse HEAD)"
  echo "patch_sha256=$(sha256sum "$PKG/xv6-uartcount.patch" | awk '{print $1}')"
  echo "uartprobe_c_sha256=$(sha256sum user/uartprobe.c | awk '{print $1}')"
  echo "--- git diff --stat (instrumented) ---"
  git diff --stat
  echo "--- kernel/plic.c ---"
  cat kernel/plic.c
  echo "--- kernel/uart.c: uartintr() ---"
  sed -n '/^uartintr(void)/,/^}/p' kernel/uart.c
  echo "--- kernel/console.c: consoleread() ---"
  sed -n '/^consoleread(/,/^}/p' kernel/console.c
  echo "--- kernel/console.c: consoleintr() ---"
  sed -n '/^consoleintr(/,/^}/p' kernel/console.c
  echo "--- kernel/trap.c: devintr() UART branch ---"
  grep -n "devintr_uart_cnt" -B2 -A4 kernel/trap.c
  echo "--- kernel/defs.h: counter externs ---"
  grep -n "_cnt" kernel/defs.h
  echo "--- kernel/sysproc.c: sys_uartcnt() ---"
  sed -n '/^sys_uartcnt(void)/,/^}/p' kernel/sysproc.c
  echo "--- kernel/syscall.h tail ---"
  tail -n 3 kernel/syscall.h
  echo "--- user/usys.pl tail ---"
  tail -n 4 user/usys.pl
  echo "--- user/user.h uartcnt ---"
  grep -n "uartcnt" user/user.h
  echo "--- Makefile _uartprobe ---"
  grep -n "_uartprobe" Makefile
} >"$OUT/source-snapshot.txt"

python3 "$PKG/qemu_driver.py" \
  --xv6-dir "$SRC" \
  --log "$OUT/run1.log" \
  --serial-prefix "$SER_PREFIX"

if [ -f "$OUT/run1.qemu.err" ]; then
  if [ -s "$OUT/run1.qemu.err" ]; then
    echo "[xo026] QEMU stderr was non-empty, see results/run1.qemu.err" >&2
  else
    rm -f "$OUT/run1.qemu.err"
  fi
fi
grep '^XO026_CNT ' "$OUT/run1.log" >"$OUT/uartcnt.log"
test "$(wc -l <"$OUT/uartcnt.log")" -eq 36

make clean >/dev/null 2>&1 || true
git checkout -- .
rm -f user/uartprobe.c
rm -f "$SER_PREFIX.in" "$SER_PREFIX.out"

src_after_diff_exit=0
git diff --exit-code >"$OUT/upstream-after.diff" || src_after_diff_exit=$?
src_after_status_empty=0
test -z "$(git status --porcelain)" && src_after_status_empty=1
test "$src_after_diff_exit" -eq 0
test "$src_after_status_empty" -eq 1

opt_after_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo026-opt-after.diff || opt_after_diff_exit=$?
opt_after_status_empty=0
test -z "$(git -C /opt/xv6 status --porcelain)" && opt_after_status_empty=1

cat >"$OUT/restore-check.txt" <<EOF
commit=$COMMIT_EXPECTED
opt_before_diff_exit=$opt_before_diff_exit
opt_before_status_empty=$opt_before_status_empty
opt_after_diff_exit=$opt_after_diff_exit
opt_after_status_empty=$opt_after_status_empty
src_before_diff_exit=$src_before_diff_exit
src_before_status_empty=$src_before_status_empty
src_after_diff_exit=$src_after_diff_exit
src_after_status_empty=$src_after_status_empty
EOF
test "$opt_before_diff_exit" -eq 0
test "$opt_before_status_empty" -eq 1
test "$opt_after_diff_exit" -eq 0
test "$opt_after_status_empty" -eq 1

git rev-parse HEAD >"$OUT/commit.txt"
echo "[xo026] experiment complete"
