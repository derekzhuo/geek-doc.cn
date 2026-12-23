#!/usr/bin/env bash
set -euo pipefail

PKG="${PKG:-/pkg}"
OUT="${OUT:-/results}"
SRC="${SRC:-/tmp/xv6-xo046}"
COMMIT_EXPECTED="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
SER_PREFIX="${SER_PREFIX:-/tmp/xo046-ser}"

mkdir -p "$OUT"

opt_before_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo046-opt-before.diff || opt_before_diff_exit=$?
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

git apply --check "$PKG/xv6-sysinfo.patch"
git apply "$PKG/xv6-sysinfo.patch"
cp "$PKG/sysinfoprobe.c" user/sysinfoprobe.c

make clean >/dev/null
if ! make -j2 kernel/kernel fs.img >/tmp/xo046-build.log 2>&1; then
  tail -n 80 /tmp/xo046-build.log >&2
  echo "[xo046] build failed" >&2
  exit 1
fi
test -f kernel/kernel
test -f fs.img
test -x user/_sysinfoprobe
test -x user/_usertests

{
  echo "commit=$(git rev-parse HEAD)"
  echo "patch_sha256=$(sha256sum "$PKG/xv6-sysinfo.patch" | awk '{print $1}')"
  echo "sysinfoprobe_c_sha256=$(sha256sum user/sysinfoprobe.c | awk '{print $1}')"
  echo "--- git diff --stat (instrumented) ---"
  git diff --stat
  echo "--- kernel/syscall.h tail ---"
  tail -n 4 kernel/syscall.h
  echo "--- kernel/syscall.c: sys_sysinfo registration ---"
  grep -n "sys_sysinfo" kernel/syscall.c
  echo "--- kernel/kalloc.c: kalloc_freepages ---"
  sed -n '/^kalloc_freepages(void)/,/^}/p' kernel/kalloc.c
  echo "--- kernel/proc.c: proc_used_count ---"
  sed -n '/^proc_used_count(void)/,/^}/p' kernel/proc.c
  echo "--- kernel/sysproc.c: sys_sysinfo ---"
  sed -n '/^sys_sysinfo(void)/,/^}/p' kernel/sysproc.c
  echo "--- Makefile _sysinfoprobe ---"
  grep -n "_sysinfoprobe" Makefile
  echo "--- user/user.h sysinfo ---"
  grep -n -A4 "struct sysinfo" user/user.h
  echo "--- user/usys.pl tail ---"
  tail -n 3 user/usys.pl
} >"$OUT/source-snapshot.txt"

python3 "$PKG/qemu_driver.py" \
  --xv6-dir "$SRC" \
  --log "$OUT/run1.log" \
  --serial-prefix "$SER_PREFIX" \
  --smp 1 \
  --cmd "sysinfoprobe
" \
  --needle "XO046_DONE" \
  --cmd-timeout 120 \
  --qemu-err "/tmp/xo046-qemu.err"
if [ -s "/tmp/xo046-qemu.err" ]; then
  cp "/tmp/xo046-qemu.err" "$OUT/run1.qemu.err"
fi
grep '^XO046' "$OUT/run1.log" >"$OUT/sysinfoprobe.log" || true
test -s "$OUT/sysinfoprobe.log"
grep -q '^XO046_DONE' "$OUT/sysinfoprobe.log"

# Regression: full usertests on the syscall-extended kernel, CPUS=1.
python3 "$PKG/qemu_driver.py" \
  --xv6-dir "$SRC" \
  --log "$OUT/usertests.log" \
  --serial-prefix "$SER_PREFIX" \
  --smp 1 \
  --cmd "usertests
" \
  --needle "ALL TESTS PASSED" \
  --cmd-timeout 900 \
  --qemu-err "/tmp/xo046-usertests-qemu.err"
if [ -s "/tmp/xo046-usertests-qemu.err" ]; then
  cp "/tmp/xo046-usertests-qemu.err" "$OUT/usertests.qemu.err"
fi

# Restore the temporary copy to the pristine upstream commit.
make clean >/dev/null 2>&1 || true
git checkout -- .
rm -f user/sysinfoprobe.c
rm -f "$SER_PREFIX.in" "$SER_PREFIX.out"

src_after_diff_exit=0
git diff --exit-code >"$OUT/upstream-after.diff" || src_after_diff_exit=$?
src_after_status_empty=0
test -z "$(git status --porcelain)" && src_after_status_empty=1
test "$src_after_diff_exit" -eq 0
test "$src_after_status_empty" -eq 1

opt_after_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo046-opt-after.diff || opt_after_diff_exit=$?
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
echo "[xo046] experiment complete"
