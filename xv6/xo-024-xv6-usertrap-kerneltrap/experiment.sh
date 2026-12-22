#!/usr/bin/env bash
set -euo pipefail

PKG="${PKG:-/pkg}"
OUT="${OUT:-/results}"
SRC="${SRC:-/tmp/xv6-xo024}"
COMMIT_EXPECTED="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
SER_PREFIX="${SER_PREFIX:-/tmp/xo024-ser}"

mkdir -p "$OUT"

# Record the pristine state of /opt/xv6 and the temporary working copy.
opt_before_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo024-opt-before.diff || opt_before_diff_exit=$?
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

git apply --check "$PKG/xv6-trapcount.patch"
git apply "$PKG/xv6-trapcount.patch"
cp "$PKG/user-trapstats.c" user/trapstats.c

make clean >/dev/null
if ! make -j2 kernel/kernel fs.img >/tmp/xo024-build.log 2>&1; then
  tail -n 80 /tmp/xo024-build.log >&2
  echo "[xo024] build failed" >&2
  exit 1
fi
test -f kernel/kernel
test -f fs.img

{
  echo "commit=$(git rev-parse HEAD)"
  echo "patch_sha256=$(sha256sum "$PKG/xv6-trapcount.patch" | awk '{print $1}')"
  echo "trapstats_c_sha256=$(sha256sum user/trapstats.c | awk '{print $1}')"
  echo "--- git diff --stat (instrumented) ---"
  git diff --stat
  echo "--- kernel/trap.c: usertrap() ---"
  sed -n '/^usertrap(void)/,/^}/p' kernel/trap.c
  echo "--- kernel/trap.c: kerneltrap() ---"
  sed -n '/^kerneltrap()/,/^}/p' kernel/trap.c
  echo "--- kernel/trap.c: devintr() ---"
  sed -n '/^devintr()/,/^}/p' kernel/trap.c
  echo "--- kernel/defs.h: counter ids ---"
  sed -n '/trap.c read-only instrumentation counters/,/extern uint64   trapcnt/p' kernel/defs.h
  echo "--- kernel/syscall.c: sys_trapcnt references ---"
  grep -n "sys_trapcnt" -B1 -A1 kernel/syscall.c
  echo "--- kernel/syscall.c: syscall() ---"
  sed -n '/^syscall(void)/,/^}/p' kernel/syscall.c
  echo "--- kernel/sysproc.c: sys_trapcnt() ---"
  sed -n '/^sys_trapcnt(void)/,/^}/p' kernel/sysproc.c
  echo "--- kernel/syscall.h tail ---"
  tail -n 3 kernel/syscall.h
  echo "--- user/usys.pl tail ---"
  tail -n 4 user/usys.pl
  echo "--- user/user.h trapcnt ---"
  grep -n "trapcnt" user/user.h
  echo "--- Makefile _trapstats ---"
  grep -n "_trapstats" Makefile
} >"$OUT/source-snapshot.txt"

python3 "$PKG/qemu_driver.py" \
  --xv6-dir "$SRC" \
  --log "$OUT/run1.log" \
  --serial-prefix "$SER_PREFIX"

if [ -f "$OUT/run1.qemu.err" ]; then
  if [ -s "$OUT/run1.qemu.err" ]; then
    echo "[xo024] QEMU stderr was non-empty, see results/run1.qemu.err" >&2
  else
    rm -f "$OUT/run1.qemu.err"
  fi
fi
grep '^XO024_CNT ' "$OUT/run1.log" >"$OUT/trapcnt.log"
test "$(wc -l <"$OUT/trapcnt.log")" -eq 48

# Restore the temporary copy to the pristine upstream commit.
make clean >/dev/null 2>&1 || true
git checkout -- .
rm -f user/trapstats.c
rm -f "$SER_PREFIX.in" "$SER_PREFIX.out"

src_after_diff_exit=0
git diff --exit-code >"$OUT/upstream-after.diff" || src_after_diff_exit=$?
src_after_status_empty=0
test -z "$(git status --porcelain)" && src_after_status_empty=1
test "$src_after_diff_exit" -eq 0
test "$src_after_status_empty" -eq 1

opt_after_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo024-opt-after.diff || opt_after_diff_exit=$?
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
echo "[xo024] experiment complete"
