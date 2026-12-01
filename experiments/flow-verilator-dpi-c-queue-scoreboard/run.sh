#!/usr/bin/env bash
# 一键复现：正常构建 + 1000 笔随机交易 PASS + 故意错序阴性对照。
# 用法：bash run.sh
set -u

echo "=== [1/4] clean ==="
make clean

echo "=== [2/4] build (normal DUT) ==="
make all

echo "=== [3/4] run 1000 random transactions, expect SCOREBOARD PASS ==="
./obj_dir/Vtb_top +SEED=20261202
rc_pass=$?
echo "normal run exit code: ${rc_pass}"

echo "=== [4/4] build buggy DUT and inject one reorder, expect first mismatch ==="
make obj_dir_bug/Vtb_top
set +e
./obj_dir_bug/Vtb_top +SEED=20261202
rc_bug=$?
set -e
echo "buggy run exit code: ${rc_bug} (nonzero is expected)"

if [ "${rc_pass}" -eq 0 ] && [ "${rc_bug}" -ne 0 ]; then
    echo "=== REPRO OK: pass run clean, buggy run caught by scoreboard ==="
else
    echo "=== REPRO UNEXPECTED: rc_pass=${rc_pass} rc_bug=${rc_bug} ==="
    exit 1
fi
