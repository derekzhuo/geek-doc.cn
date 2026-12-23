#!/usr/bin/env bash
set -euo pipefail

PKG="${PKG:-/pkg}"
OUT="${OUT:-/results}"
SRC="${SRC:-/tmp/xv6-xo015}"
COMMIT_EXPECTED="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
SER_PREFIX="${SER_PREFIX:-/tmp/xo015-ser}"

mkdir -p "$OUT"

# Record the pristine state of /opt/xv6 and the temporary working copy.
opt_before_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo015-opt-before.diff || opt_before_diff_exit=$?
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

git apply --check "$PKG/xv6-ptprobe.patch"
git apply "$PKG/xv6-ptprobe.patch"
cp "$PKG/ptprobe.c" user/ptprobe.c

make clean >/dev/null
if ! make -j2 kernel/kernel fs.img >/tmp/xo015-build.log 2>&1; then
  tail -n 80 /tmp/xo015-build.log >&2
  echo "[xo015] build failed" >&2
  exit 1
fi
test -f kernel/kernel
test -f fs.img
test -x user/_ptprobe

riscv64-unknown-elf-nm kernel/kernel | grep -E ' (trampoline|uservec|userret)$' >"$OUT/kernel-symbols.txt"

{
  echo "commit=$(git rev-parse HEAD)"
  echo "patch_sha256=$(sha256sum "$PKG/xv6-ptprobe.patch" | awk '{print $1}')"
  echo "ptprobe_c_sha256=$(sha256sum user/ptprobe.c | awk '{print $1}')"
  echo "--- git diff --stat (instrumented) ---"
  git diff --stat
  echo "--- kernel/memlayout.h macros ---"
  grep -nE '^#define (TRAMPOLINE|KSTACK|TRAPFRAME)' kernel/memlayout.h
  echo "--- kernel/defs.h: kernel_pagetable declarations ---"
  grep -n "kernel_pagetable" kernel/defs.h || true
  echo "--- kernel/syscall.h tail ---"
  tail -n 3 kernel/syscall.h
  echo "--- kernel/syscall.c: sys_ptprobe references ---"
  grep -n "sys_ptprobe" -B1 -A1 kernel/syscall.c
  echo "--- kernel/sysproc.c: sys_ptprobe() ---"
  sed -n '/^sys_ptprobe(void)/,/^}/p' kernel/sysproc.c
  echo "--- user/user.h: ptprobe ---"
  grep -n "ptprobe" user/user.h
  echo "--- user/usys.pl tail ---"
  tail -n 3 user/usys.pl
  echo "--- Makefile _ptprobe ---"
  grep -n "_ptprobe" Makefile
  echo "--- ptprobe ELF symbol of marker_buf ---"
  riscv64-unknown-elf-nm user/_ptprobe | grep -E ' (marker_buf|main|_main)$' || true
  echo "--- kernel/trampoline.S: uservec ---"
  sed -n '/^uservec:/,/^jalr t0/p' kernel/trampoline.S
  echo "--- kernel/trampoline.S: userret ---"
  sed -n '/^userret:/,/sret/p' kernel/trampoline.S
  echo "--- kernel/trap.c: trapframe->epc ---"
  grep -n "trapframe->epc" kernel/trap.c
  echo "--- kernel/trap.c: prepare_return() ---"
  sed -n '/^prepare_return(void)/,/^}/p' kernel/trap.c
} >"$OUT/source-snapshot.txt"

python3 "$PKG/qemu_driver.py" \
  --xv6-dir "$SRC" \
  --log "$OUT/run1.log" \
  --serial-prefix "$SER_PREFIX" \
  --qemu-err /tmp/xo015-qemu.err

if [ -f /tmp/xo015-qemu.err ]; then
  if [ -s /tmp/xo015-qemu.err ]; then
    cp /tmp/xo015-qemu.err "$OUT/run1.qemu.err"
  fi
fi
grep '^XO015' "$OUT/run1.log" >"$OUT/ptprobe.log" || true
test -s "$OUT/ptprobe.log"
grep -q '^XO015_DONE ' "$OUT/ptprobe.log"

# Restore the temporary copy to the pristine upstream commit.
make clean >/dev/null 2>&1 || true
git checkout -- .
rm -f user/ptprobe.c
rm -f "$SER_PREFIX.in" "$SER_PREFIX.out"

src_after_diff_exit=0
git diff --exit-code >"$OUT/upstream-after.diff" || src_after_diff_exit=$?
src_after_status_empty=0
test -z "$(git status --porcelain)" && src_after_status_empty=1
test "$src_after_diff_exit" -eq 0
test "$src_after_status_empty" -eq 1

opt_after_diff_exit=0
git -C /opt/xv6 diff --exit-code >/tmp/xo015-opt-after.diff || opt_after_diff_exit=$?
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
echo "[xo015] experiment complete"
