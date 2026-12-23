#!/usr/bin/env bash
set -euo pipefail

PKG="${PKG:-/pkg}"
OUT="${OUT:-/results}"
SRC="${SRC:-/tmp/xv6-xo037}"
COMMIT_EXPECTED="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
SER_PREFIX="${SER_PREFIX:-/tmp/xo037-ser}"

mkdir -p "$OUT"

opt_before_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo037-opt-before.diff || opt_before_diff_exit=$?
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

git apply --check "$PKG/xv6-reapstat.patch"
git apply "$PKG/xv6-reapstat.patch"
cp "$PKG/reapprobe.c" user/reapprobe.c

make clean >/dev/null
if ! make -j2 kernel/kernel fs.img >/tmp/xo037-build.log 2>&1; then
  tail -n 80 /tmp/xo037-build.log >&2
  echo "[xo037] build failed" >&2
  exit 1
fi
test -f kernel/kernel
test -f fs.img
test -x user/_reapprobe
test -x user/_usertests

{
  echo "commit=$(git rev-parse HEAD)"
  echo "patch_sha256=$(sha256sum "$PKG/xv6-reapstat.patch" | awk '{print $1}')"
  echo "reapprobe_c_sha256=$(sha256sum user/reapprobe.c | awk '{print $1}')"
  echo "--- git diff --stat (instrumented) ---"
  git diff --stat
  echo "--- kernel/syscall.h tail ---"
  tail -n 4 kernel/syscall.h
  echo "--- kernel/syscall.c: sys_reapstat registration ---"
  grep -n "sys_reapstat" kernel/syscall.c
  echo "--- kernel/proc.c: counter declarations ---"
  sed -n '/^\/\/ XO037:/,/^$/p' kernel/proc.c
  echo "--- kernel/proc.c: reparent ---"
  sed -n '/^reparent(struct proc/,/^}/p' kernel/proc.c
  echo "--- kernel/proc.c: kexit ---"
  sed -n '/^kexit(int status)/,/^}/p' kernel/proc.c
  echo "--- kernel/proc.c: freeproc ---"
  sed -n '/^freeproc(struct proc/,/^}/p' kernel/proc.c
  echo "--- kernel/proc.c: kwait reap line ---"
  grep -n "reapstat_wait_reaped\|freeproc(pp)" kernel/proc.c
  echo "--- kernel/sysproc.c: sys_reapstat ---"
  sed -n '/^sys_reapstat(void)/,/^}/p' kernel/sysproc.c
  echo "--- Makefile _reapprobe ---"
  grep -n "_reapprobe" Makefile
  echo "--- user/user.h reapstat ---"
  grep -n "reapstat" user/user.h
  echo "--- user/usys.pl tail ---"
  tail -n 3 user/usys.pl
} >"$OUT/source-snapshot.txt"

python3 "$PKG/qemu_driver.py" \
  --xv6-dir "$SRC" \
  --log "$OUT/run1.log" \
  --serial-prefix "$SER_PREFIX" \
  --smp 1 \
  --cmd "reapprobe
" \
  --needle "XO037_DONE" \
  --cmd-timeout 120 \
  --qemu-err "/tmp/xo037-qemu.err"
if [ -s "/tmp/xo037-qemu.err" ]; then
  cp "/tmp/xo037-qemu.err" "$OUT/run1.qemu.err"
fi
grep '^XO037' "$OUT/run1.log" >"$OUT/reapprobe.log" || true
test -s "$OUT/reapprobe.log"
grep -q '^XO037_DONE' "$OUT/reapprobe.log"

# Restore the temporary copy to the pristine upstream commit.
make clean >/dev/null 2>&1 || true
git checkout -- .
rm -f user/reapprobe.c
rm -f "$SER_PREFIX.in" "$SER_PREFIX.out"

src_after_diff_exit=0
git diff --exit-code >"$OUT/upstream-after.diff" || src_after_diff_exit=$?
src_after_status_empty=0
test -z "$(git status --porcelain)" && src_after_status_empty=1
test "$src_after_diff_exit" -eq 0
test "$src_after_status_empty" -eq 1

opt_after_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo037-opt-after.diff || opt_after_diff_exit=$?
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
echo "[xo037] experiment complete"
