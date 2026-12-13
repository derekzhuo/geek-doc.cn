#!/usr/bin/env bash
# 外部状态失败边界三连：naive 空句柄崩溃、文件被截断、文件被移走。
set -uo pipefail
cd "$(dirname "$0")/.."
N=${N:-2000000}; M=${M:-1500000}
D=results/failure; mkdir -p "$D"; rm -f "$D"/*

snapshot() { # $1=工作目录
  mkdir -p "$1"; rm -rf "$1"/*
  DPI_LOG_PATH=$1/dpi.bin obj_dir/save/Vacc_model "$M" "$1/snap.vmss" >"$1/save.log"
}

echo "== [1/3] naive: 假设句柄随快照恢复，实测崩溃 =="
snapshot "$D/naive"
set +e
DPI_LOG_PATH=$D/naive/dpi.bin obj_dir/restore/Vacc_model \
  "$D/naive/snap.vmss" "$M" "$N" >"$D/naive-crash.log" 2>&1
code=$?
set -e
echo "naive exit code=$code (139=SIGSEGV)" | tee -a "$D/naive-crash.log"

echo "== [2/3] truncate: 恢复前外部文件被截断一半 =="
snapshot "$D/trunc"
full=$(stat -c %s "$D/trunc/dpi.bin")
half=$((full / 2))
truncate -s "$half" "$D/trunc/dpi.bin"
echo "original size=$full truncated to=$half" | tee "$D/truncate.log"
DPI_LOG_PATH=$D/trunc/dpi.bin DPI_RECOVERY=reopen \
  obj_dir/restore/Vacc_model "$D/trunc/snap.vmss" "$M" "$N" >>"$D/truncate.log" 2>&1 || true
now=$(stat -c %s "$D/trunc/dpi.bin")
echo "post-restore size=$now (intact prefix reference=$full), missing=$((full - now))" | tee -a "$D/truncate.log"
echo "first record after damage (cycle field):" | tee -a "$D/truncate.log"
od -An -tu4 -j0 -N4 "$D/trunc/dpi.bin" | tee -a "$D/truncate.log"

echo "== [3/3] moved: 恢复前外部文件被移走 =="
snapshot "$D/moved"
mv "$D/moved/dpi.bin" "$D/moved/dpi.bin.old"
DPI_LOG_PATH=$D/moved/dpi.bin DPI_RECOVERY=reopen \
  obj_dir/restore/Vacc_model "$D/moved/snap.vmss" "$M" "$N" >"$D/moved.log" 2>&1 || true
newsize=$(stat -c %s "$D/moved/dpi.bin")
oldsize=$(stat -c %s "$D/moved/dpi.bin.old")
echo "old file size=$oldsize, recreated file size=$newsize, pre-snapshot records missing from new file" \
  | tee -a "$D/moved.log"
echo "first record cycle in recreated file (should be inside tail phase >= $M):" | tee -a "$D/moved.log"
od -An -tu4 -j0 -N4 "$D/moved/dpi.bin" | tee -a "$D/moved.log"
echo "ALL FAILURE SCENARIOS DONE"
