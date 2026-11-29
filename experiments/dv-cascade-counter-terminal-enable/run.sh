#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

rm -rf build results
mkdir -p build results
node gen_stimulus.mjs build/stimulus.hex build/stimulus.csv
node verify.mjs --write-expected build/stimulus.csv results/expected.csv

iverilog -g2012 -Wall -s tb_cascade_counter \
  -o build/normal.vvp cascade_counter.sv tb_cascade_counter.sv
iverilog -g2012 -Wall -DBUG_EARLY_TERMINAL -s tb_cascade_counter \
  -o build/fault.vvp cascade_counter.sv tb_cascade_counter.sv
iverilog -g2012 -Wall -DRECOVERY_RUN -s tb_cascade_counter \
  -o build/recovery.vvp cascade_counter.sv tb_cascade_counter.sv

set +e
vvp build/normal.vvp +STIMULUS=build/stimulus.hex +CSV=results/normal.csv \
  > results/normal.log 2>&1
normal_rc=$?
vvp build/fault.vvp +STIMULUS=build/stimulus.hex +CSV=results/fault.csv \
  > results/fault.log 2>&1
fault_rc=$?
vvp build/recovery.vvp +STIMULUS=build/stimulus.hex +CSV=results/recovery.csv \
  > results/recovery.log 2>&1
recovery_rc=$?
set -e

printf 'RAW_VVP_EXIT normal=%d fault=%d recovery=%d\n' \
  "$normal_rc" "$fault_rc" "$recovery_rc"

printf '%s\n' 'EXPECTED_DIFF_BEGIN'
set +e
diff -u results/expected.csv results/normal.csv
expected_diff_rc=$?
cmp -s results/normal.csv results/recovery.csv
recovery_csv_cmp_rc=$?
cmp -s results/normal.log results/recovery.log
recovery_log_cmp_rc=$?
set -e
printf '%s\n' 'EXPECTED_DIFF_END'

# 独立参考模型逐拍重建三份 CSV，并核验所有原始退出码和比较返回码。
node verify.mjs build/stimulus.csv results \
  "$normal_rc" "$fault_rc" "$recovery_rc" \
  "$expected_diff_rc" "$recovery_csv_cmp_rc" "$recovery_log_cmp_rc"
