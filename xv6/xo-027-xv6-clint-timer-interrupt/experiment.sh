#!/usr/bin/env bash
set -euo pipefail

PKG="${PKG:-/pkg}"
OUT="${OUT:-/results}"
SRC="${SRC:-/tmp/xv6-xo027}"
COMMIT_EXPECTED="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
SER_PREFIX="${SER_PREFIX:-/tmp/xo027-ser}"
TRAP_INSTR=/tmp/xo027-trap-instr.c

mkdir -p "$OUT"

opt_before_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo027-opt-before.diff || opt_before_diff_exit=$?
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

git apply --check "$PKG/xv6-tickcount.patch"
git apply "$PKG/xv6-tickcount.patch"
cp "$PKG/timerprobe.c" user/timerprobe.c

make clean >/dev/null
if ! make -j2 kernel/kernel fs.img >/tmp/xo027-build.log 2>&1; then
  tail -n 80 /tmp/xo027-build.log >&2
  echo "[xo027] build failed" >&2
  exit 1
fi
test -f kernel/kernel
test -f fs.img
cp kernel/trap.c "$TRAP_INSTR"

{
  echo "commit=$(git rev-parse HEAD)"
  echo "patch_sha256=$(sha256sum "$PKG/xv6-tickcount.patch" | awk '{print $1}')"
  echo "timerprobe_c_sha256=$(sha256sum user/timerprobe.c | awk '{print $1}')"
  echo "--- git diff --stat (instrumented) ---"
  git diff --stat
  echo "--- kernel/trap.c: timer counters ---"
  grep -n "_cnt_i\|_cnt;" kernel/trap.c | head -20
  echo "--- kernel/trap.c: usertrap timer branch ---"
  grep -n "ut_timer_cnt" -B3 -A4 kernel/trap.c
  echo "--- kernel/trap.c: kerneltrap timer branch ---"
  grep -n "kt_timer_cnt" -B3 -A4 kernel/trap.c
  echo "--- kernel/trap.c: clockintr() ---"
  sed -n '/^clockintr()/,/^}/p' kernel/trap.c
  echo "--- kernel/trap.c: devintr() timer branch ---"
  grep -n "devintr_timer_cnt" -B3 -A4 kernel/trap.c
  echo "--- kernel/proc.c: yield() ---"
  sed -n '/^yield(void)/,/^}/p' kernel/proc.c
  echo "--- kernel/sysproc.c: sys_tickcnt() ---"
  sed -n '/^sys_tickcnt(void)/,/^}/p' kernel/sysproc.c
  echo "--- kernel/syscall.h tail ---"
  tail -n 3 kernel/syscall.h
  echo "--- user/usys.pl tail ---"
  tail -n 4 user/usys.pl
  echo "--- user/user.h tickcnt ---"
  grep -n "tickcnt" user/user.h
  echo "--- Makefile _timerprobe ---"
  grep -n "_timerprobe" Makefile
} >"$OUT/source-snapshot.txt"

: >"$OUT/intervals.log"
for spec in 100000:200 1000000:20 5000000:4; do
  IV="${spec%%:*}"
  N="${spec##*:}"
  cp "$TRAP_INSTR" kernel/trap.c
  sed -i "s/r_time() + 1000000/r_time() + $IV/" kernel/trap.c
  test "$(grep -c "r_time() + $IV" kernel/trap.c)" -eq 1
  if ! make -j2 kernel/kernel >/tmp/xo027-build-"$IV".log 2>&1; then
    tail -n 80 /tmp/xo027-build-"$IV".log >&2
    echo "[xo027] kernel rebuild failed iv=$IV" >&2
    exit 1
  fi
  python3 "$PKG/qemu_driver.py" \
    --xv6-dir "$SRC" \
    --log "$OUT/run-$IV.log" \
    --serial-prefix "$SER_PREFIX" \
    --pause-ticks "$N"
  ERR="$OUT/run-$IV.qemu.err"
  if [ -f "$ERR" ]; then
    if [ -s "$ERR" ] && ! grep -vE '^qemu-system-riscv64: terminating on signal 15 from pid [0-9]+ \(python3\)$' "$ERR" | grep -q .; then
      rm -f "$ERR"
    fi
  fi
  grep '^XO027_CNT ' "$OUT/run-$IV.log" >"$OUT/tickcnt-$IV.log"
  test "$(wc -l <"$OUT/tickcnt-$IV.log")" -eq 12
  printf 'interval=%s pause_ticks=%s timer_line=%s kernel_sha256=%s\n' \
    "$IV" "$N" "$(grep -o "w_stimecmp(r_time() + $IV)" kernel/trap.c | head -n1 | tr -d ' ')" \
    "$(sha256sum kernel/kernel | awk '{print $1}')" >>"$OUT/intervals.log"
done

make clean >/dev/null 2>&1 || true
git checkout -- .
rm -f user/timerprobe.c
rm -f "$SER_PREFIX.in" "$SER_PREFIX.out"

src_after_diff_exit=0
git diff --exit-code >"$OUT/upstream-after.diff" || src_after_diff_exit=$?
src_after_status_empty=0
test -z "$(git status --porcelain)" && src_after_status_empty=1
test "$src_after_diff_exit" -eq 0
test "$src_after_status_empty" -eq 1

opt_after_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo027-opt-after.diff || opt_after_diff_exit=$?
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
echo "[xo027] experiment complete"
