#!/usr/bin/env bash
set -euo pipefail

PKG="${PKG:-/pkg}"
OUT="${OUT:-/results}"
SRC="${SRC:-/tmp/xv6-xo017}"
COMMIT_EXPECTED="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
SER_PREFIX="${SER_PREFIX:-/tmp/xo017-ser}"

mkdir -p "$OUT"

opt_before_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo017-opt-before.diff || opt_before_diff_exit=$?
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

git apply --check "$PKG/xv6-sbrkstat.patch"
git apply "$PKG/xv6-sbrkstat.patch"
cp "$PKG/sbrkprobe.c" user/sbrkprobe.c

make clean >/dev/null
if ! make -j2 kernel/kernel fs.img >/tmp/xo017-build.log 2>&1; then
  tail -n 80 /tmp/xo017-build.log >&2
  echo "[xo017] build failed" >&2
  exit 1
fi
test -f kernel/kernel
test -f fs.img
test -x user/_sbrkprobe
test -x user/_usertests

{
  echo "commit=$(git rev-parse HEAD)"
  echo "patch_sha256=$(sha256sum "$PKG/xv6-sbrkstat.patch" | awk '{print $1}')"
  echo "sbrkprobe_c_sha256=$(sha256sum user/sbrkprobe.c | awk '{print $1}')"
  echo "--- git diff --stat (instrumented) ---"
  git diff --stat
  echo "--- git status --short ---"
  git status --short
  echo "--- kernel/syscall.h tail ---"
  tail -n 5 kernel/syscall.h
  echo "--- kernel/syscall.c: sbrkstat registration ---"
  grep -n "sbrkstat\|sbrkpt" kernel/syscall.c
  echo "--- kernel/sbrkstat.h ---"
  sed -n '/^struct sbrkstat/,/^};/p' kernel/sbrkstat.h
  echo "--- kernel/sysproc.c: counter definition ---"
  grep -n "struct sbrkstat sbrkst" kernel/sysproc.c
  echo "--- kernel/sysproc.c: XO017 sys_sbrk sites ---"
  sed -n '/^sbrk_record_fail/,/^}/p' kernel/sysproc.c
  sed -n '/^sys_sbrk(void)/,/^}/p' kernel/sysproc.c
  echo "--- kernel/sysproc.c: sys_sbrkstat / sys_sbrkpt ---"
  sed -n '/^sys_sbrkstat(void)/,/^}/p' kernel/sysproc.c
  sed -n '/^sys_sbrkpt(void)/,/^}/p' kernel/sysproc.c
  echo "--- kernel/proc.c: growproc ---"
  sed -n '/^growproc(int n)/,/^}/p' kernel/proc.c
  echo "--- kernel/vm.c: sbrkst sites ---"
  grep -n "sbrkst" kernel/vm.c
  echo "--- kernel/vm.c: uvmalloc ---"
  sed -n '/^uvmalloc(/,/^}/p' kernel/vm.c
  echo "--- kernel/vm.c: uvmdealloc ---"
  sed -n '/^uvmdealloc(/,/^}/p' kernel/vm.c
  echo "--- kernel/vm.c: vmfault ---"
  sed -n '/^vmfault(/,/^}/p' kernel/vm.c
  echo "--- Makefile _sbrkprobe ---"
  grep -n "_sbrkprobe" Makefile
  echo "--- user/user.h sbrkstat ---"
  grep -n "sbrkstat\|sbrkpt" user/user.h
  echo "--- user/usys.pl tail ---"
  tail -n 4 user/usys.pl
} >"$OUT/source-snapshot.txt"

python3 "$PKG/qemu_driver.py" \
  --xv6-dir "$SRC" \
  --log "$OUT/run1.log" \
  --serial-prefix "$SER_PREFIX" \
  --smp 1 \
  --cmd "sbrkprobe
" \
  --needle "XO017_DONE" \
  --cmd-timeout 180 \
  --qemu-err "/tmp/xo017-qemu.err"
if [ -s "/tmp/xo017-qemu.err" ]; then
  cp "/tmp/xo017-qemu.err" "$OUT/run1.qemu.err"
fi
grep -E '^(XO017_|  (C1|C2|L|PT) )' "$OUT/run1.log" >"$OUT/sbrkprobe.log" || true
test -s "$OUT/sbrkprobe.log"
grep -q '^XO017_DONE' "$OUT/sbrkprobe.log"

# Restore the temporary copy to the pristine upstream commit.
make clean >/dev/null 2>&1 || true
git checkout -- .
rm -f user/sbrkprobe.c kernel/sbrkstat.h
rm -f "$SER_PREFIX.in" "$SER_PREFIX.out"

src_after_diff_exit=0
git diff --exit-code >"$OUT/upstream-after.diff" || src_after_diff_exit=$?
src_after_status_empty=0
test -z "$(git status --porcelain)" && src_after_status_empty=1
test "$src_after_diff_exit" -eq 0
test "$src_after_status_empty" -eq 1

opt_after_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo017-opt-after.diff || opt_after_diff_exit=$?
opt_after_status_empty=0
test -z "$(git -C /opt/xv6 status --porcelain)" && opt_after_status_empty=1

cat >"$OUT/restore-check.txt" <<EOF2
commit=$COMMIT_EXPECTED
opt_before_diff_exit=$opt_before_diff_exit
opt_before_status_empty=$opt_before_status_empty
opt_after_diff_exit=$opt_after_diff_exit
opt_after_status_empty=$opt_after_status_empty
src_before_diff_exit=$src_before_diff_exit
src_before_status_empty=$src_before_status_empty
src_after_diff_exit=$src_after_diff_exit
src_after_status_empty=$src_after_status_empty
EOF2
test "$opt_before_diff_exit" -eq 0
test "$opt_before_status_empty" -eq 1
test "$opt_after_diff_exit" -eq 0
test "$opt_after_status_empty" -eq 1

git rev-parse HEAD >"$OUT/commit.txt"
echo "[xo017] experiment complete"
