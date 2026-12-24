#!/usr/bin/env bash
set -euo pipefail

PKG="${PKG:-/pkg}"
OUT="${OUT:-/results}"
SRC="${SRC:-/tmp/xv6-xo043}"
COMMIT_EXPECTED="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
SER_PREFIX="${SER_PREFIX:-/tmp/xo043-ser}"

mkdir -p "$OUT"

opt_before_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo043-opt-before.diff || opt_before_diff_exit=$?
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

git apply --check "$PKG/xv6-execstat.patch"
git apply "$PKG/xv6-execstat.patch"
cp "$PKG/execprobe.c" user/execprobe.c

make clean >/dev/null
if ! make -j2 kernel/kernel fs.img >/tmp/xo043-build.log 2>&1; then
  tail -n 80 /tmp/xo043-build.log >&2
  echo "[xo043] build failed" >&2
  exit 1
fi
test -f kernel/kernel
test -f fs.img
test -x user/_execprobe
test -x user/_usertests

{
  echo "commit=$(git rev-parse HEAD)"
  echo "patch_sha256=$(sha256sum "$PKG/xv6-execstat.patch" | awk '{print $1}')"
  echo "execprobe_c_sha256=$(sha256sum user/execprobe.c | awk '{print $1}')"
  echo "--- git diff --stat (instrumented) ---"
  git diff --stat
  echo "--- kernel/syscall.h tail ---"
  tail -n 4 kernel/syscall.h
  echo "--- kernel/syscall.c: sys_execstat registration ---"
  grep -n "sys_execstat" kernel/syscall.c
  echo "--- kernel/exec.c: counter declarations ---"
  sed -n '/^\/\/ XO043:/,/^$/p' kernel/exec.c
  echo "--- kernel/exec.c: XO043 counter sites ---"
  grep -n "XO043" kernel/exec.c
  echo "--- kernel/exec.c: bad path ---"
  sed -n '/^bad:/,/^}/p' kernel/exec.c
  echo "--- kernel/sysfile.c: sys_exec ---"
  sed -n '/^\/\/ XO043: counters live/,/^}/p' kernel/sysfile.c
  echo "--- kernel/sysproc.c: sys_execstat ---"
  sed -n '/^sys_execstat(void)/,/^}/p' kernel/sysproc.c
  echo "--- Makefile _execprobe ---"
  grep -n "_execprobe" Makefile
  echo "--- user/user.h execstat ---"
  grep -n "execstat" user/user.h
  echo "--- user/usys.pl tail ---"
  tail -n 3 user/usys.pl
} >"$OUT/source-snapshot.txt"

python3 "$PKG/qemu_driver.py" \
  --xv6-dir "$SRC" \
  --log "$OUT/run1.log" \
  --serial-prefix "$SER_PREFIX" \
  --smp 1 \
  --cmd "execprobe
" \
  --needle "XO043_DONE" \
  --cmd-timeout 180 \
  --qemu-err "/tmp/xo043-qemu.err"
if [ -s "/tmp/xo043-qemu.err" ]; then
  cp "/tmp/xo043-qemu.err" "$OUT/run1.qemu.err"
fi
grep -E '^XO043' "$OUT/run1.log" >"$OUT/execprobe.log" || true
test -s "$OUT/execprobe.log"
grep -q '^XO043_DONE' "$OUT/execprobe.log"

# Restore the temporary copy to the pristine upstream commit.
make clean >/dev/null 2>&1 || true
git checkout -- .
rm -f user/execprobe.c
rm -f "$SER_PREFIX.in" "$SER_PREFIX.out"

src_after_diff_exit=0
git diff --exit-code >"$OUT/upstream-after.diff" || src_after_diff_exit=$?
src_after_status_empty=0
test -z "$(git status --porcelain)" && src_after_status_empty=1
test "$src_after_diff_exit" -eq 0
test "$src_after_status_empty" -eq 1

opt_after_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo043-opt-after.diff || opt_after_diff_exit=$?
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
echo "[xo043] experiment complete"
