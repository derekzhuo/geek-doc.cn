#!/usr/bin/env bash
set -euo pipefail

PKG="${PKG:-/pkg}"
OUT="${OUT:-/results}"
SRC="${SRC:-/tmp/xv6-xo036}"
COMMIT_EXPECTED="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
SER_PREFIX="${SER_PREFIX:-/tmp/xo036-ser}"

mkdir -p "$OUT"

opt_before_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo036-opt-before.diff || opt_before_diff_exit=$?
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

git apply --check "$PKG/xv6-slpstat.patch"
git apply "$PKG/xv6-slpstat.patch"
cp "$PKG/sleepprobe.c" user/sleepprobe.c

make clean >/dev/null
if ! make -j2 kernel/kernel fs.img >/tmp/xo036-build.log 2>&1; then
  tail -n 80 /tmp/xo036-build.log >&2
  echo "[xo036] build failed" >&2
  exit 1
fi
test -f kernel/kernel
test -f fs.img
test -x user/_sleepprobe

{
  echo "commit=$(git rev-parse HEAD)"
  echo "patch_sha256=$(sha256sum "$PKG/xv6-slpstat.patch" | awk '{print $1}')"
  echo "sleepprobe_c_sha256=$(sha256sum user/sleepprobe.c | awk '{print $1}')"
  echo "--- git diff --stat (instrumented) ---"
  git diff --stat
  echo "--- kernel/proc.c: XO036 counters and slpstat_tag ---"
  sed -n '/^\/\/ XO036:/,/^}/p' kernel/proc.c
  echo "--- kernel/proc.c: sleep_prepare / sleep / wakeup ---"
  sed -n '/^sleep_prepare(void)/,/^}/p' kernel/proc.c
  sed -n '/^sleep(void)/,/^}/p' kernel/proc.c
  sed -n '/^wakeup(void)/,/^}/p' kernel/proc.c
  echo "--- kernel/proc.c: kwait channel registration ---"
  grep -n "slpstat_wait_chan\|sleep_prepare(p)" kernel/proc.c
  echo "--- kernel/pipe.c: channel export and pipealloc ---"
  grep -n "slpstat_pipe_" kernel/pipe.c
  echo "--- kernel/console.c: console channel export ---"
  grep -n "slpstat_cons_r_chan" kernel/console.c
  echo "--- kernel/syscall.h tail ---"
  tail -n 3 kernel/syscall.h
  echo "--- kernel/syscall.c: sys_slpstat ---"
  grep -n "sys_slpstat" kernel/syscall.c
  echo "--- kernel/sysproc.c: sys_slpstat ---"
  sed -n '/^sys_slpstat(void)/,/^}/p' kernel/sysproc.c
  echo "--- Makefile _sleepprobe ---"
  grep -n "_sleepprobe" Makefile
  echo "--- user/user.h: slpstat ---"
  grep -n "slpstat" user/user.h
  echo "--- user/usys.pl tail ---"
  tail -n 3 user/usys.pl
} >"$OUT/source-snapshot.txt"

python3 "$PKG/qemu_driver.py" \
  --xv6-dir "$SRC" \
  --log "$OUT/run1.log" \
  --serial-prefix "$SER_PREFIX" \
  --smp 1 \
  --qemu-err "/tmp/xo036-qemu.err"
if [ -s "/tmp/xo036-qemu.err" ]; then
  cp "/tmp/xo036-qemu.err" "$OUT/run1.qemu.err"
fi
grep '^XO036' "$OUT/run1.log" >"$OUT/sleepprobe.log" || true
test -s "$OUT/sleepprobe.log"
grep -q '^XO036_DONE' "$OUT/sleepprobe.log"

# Restore the temporary copy to the pristine upstream commit.
make clean >/dev/null 2>&1 || true
git checkout -- .
rm -f user/sleepprobe.c
rm -f "$SER_PREFIX.in" "$SER_PREFIX.out"

src_after_diff_exit=0
git diff --exit-code >"$OUT/upstream-after.diff" || src_after_diff_exit=$?
src_after_status_empty=0
test -z "$(git status --porcelain)" && src_after_status_empty=1
test "$src_after_diff_exit" -eq 0
test "$src_after_status_empty" -eq 1

opt_after_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo036-opt-after.diff || opt_after_diff_exit=$?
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
echo "[xo036] experiment complete"
