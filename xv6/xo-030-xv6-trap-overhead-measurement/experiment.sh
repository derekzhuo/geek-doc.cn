#!/usr/bin/env bash
set -euo pipefail

PKG="${PKG:-/pkg}"
OUT="${OUT:-/results}"
SRC="${SRC:-/tmp/xv6-xo030}"
COMMIT_EXPECTED="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
SER_PREFIX="${SER_PREFIX:-/tmp/xo030-ser}"

mkdir -p "$OUT"

opt_before_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo030-opt-before.diff || opt_before_diff_exit=$?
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

git apply --check "$PKG/xv6-trapcost.patch"
git apply "$PKG/xv6-trapcost.patch"
cp "$PKG/costprobe.c" user/costprobe.c

make clean >/dev/null
if ! make -j2 kernel/kernel fs.img >/tmp/xo030-build.log 2>&1; then
  tail -n 80 /tmp/xo030-build.log >&2
  echo "[xo030] build failed" >&2
  exit 1
fi
test -f kernel/kernel
test -f fs.img
test -x user/_costprobe

{
  echo "commit=$(git rev-parse HEAD)"
  echo "patch_sha256=$(sha256sum "$PKG/xv6-trapcost.patch" | awk '{print $1}')"
  echo "costprobe_c_sha256=$(sha256sum user/costprobe.c | awk '{print $1}')"
  echo "--- git diff --stat (instrumented) ---"
  git diff --stat
  echo "--- kernel/start.c: timerinit counter setup ---"
  sed -n '/^timerinit()/,/^}/p' kernel/start.c
  echo "--- kernel/riscv.h: r_rdcycle and w_scounteren ---"
  sed -n '/^static inline uint64$/,/^}/p' kernel/riscv.h | grep -n -A8 "r_rdcycle" || true
  grep -n -A5 "r_rdcycle\|w_scounteren" kernel/riscv.h
  echo "--- kernel/syscall.h tail ---"
  tail -n 3 kernel/syscall.h
  echo "--- kernel/syscall.c: sys_trapcost references ---"
  grep -n "sys_trapcost" -B1 -A1 kernel/syscall.c
  echo "--- kernel/sysproc.c: sys_trapcost() ---"
  sed -n '/^sys_trapcost(void)/,/^}/p' kernel/sysproc.c
  echo "--- kernel/trap.c: trip-marked functions ---"
  grep -n "trap_record\|trap_stats\|r_rdcycle\|SYS_trapcost" kernel/trap.c
  echo "--- kernel/trap.c: trapinit() ---"
  sed -n '/^trapinit(void)/,/^}/p' kernel/trap.c
  echo "--- kernel/trap.c: usertrap() ---"
  sed -n '/^usertrap(void)/,/^}/p' kernel/trap.c
  echo "--- kernel/trap.c: kerneltrap() ---"
  sed -n '/^kerneltrap()/,/^}/p' kernel/trap.c
  echo "--- kernel/trap.c: devintr() ---"
  sed -n '/^devintr()/,/^}/p' kernel/trap.c
  echo "--- Makefile _costprobe ---"
  grep -n "_costprobe" Makefile
  echo "--- user/user.h: trapcost ---"
  grep -n "trapcost" user/user.h
  echo "--- user/usys.pl tail ---"
  tail -n 3 user/usys.pl
} >"$OUT/source-snapshot.txt"

for smp in 1 2 4; do
  python3 "$PKG/qemu_driver.py" \
    --xv6-dir "$SRC" \
    --log "$OUT/run-cp${smp}.log" \
    --serial-prefix "$SER_PREFIX-cp${smp}" \
    --smp "$smp" \
    --qemu-err "/tmp/xo030-qemu-cp${smp}.err"
  if [ -s "/tmp/xo030-qemu-cp${smp}.err" ]; then
    cp "/tmp/xo030-qemu-cp${smp}.err" "$OUT/run-cp${smp}.qemu.err"
  fi
  grep '^XO030' "$OUT/run-cp${smp}.log" >"$OUT/cost-probe-cp${smp}.log" || true
  test -s "$OUT/cost-probe-cp${smp}.log"
  grep -q '^XO030_DONE ' "$OUT/cost-probe-cp${smp}.log"
  rm -f "$SER_PREFIX-cp${smp}.in" "$SER_PREFIX-cp${smp}.out"
done

# Restore the temporary copy to the pristine upstream commit.
make clean >/dev/null 2>&1 || true
git checkout -- .
rm -f user/costprobe.c
rm -f "$SER_PREFIX-cp1.in" "$SER_PREFIX-cp1.out" "$SER_PREFIX-cp2.in" "$SER_PREFIX-cp2.out" "$SER_PREFIX-cp4.in" "$SER_PREFIX-cp4.out"

src_after_diff_exit=0
git diff --exit-code >"$OUT/upstream-after.diff" || src_after_diff_exit=$?
src_after_status_empty=0
test -z "$(git status --porcelain)" && src_after_status_empty=1
test "$src_after_diff_exit" -eq 0
test "$src_after_status_empty" -eq 1

opt_after_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo030-opt-after.diff || opt_after_diff_exit=$?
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
echo "[xo030] experiment complete"
