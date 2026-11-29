#!/bin/bash
set -u -o pipefail

rm -rf build results
mkdir -p build results
node oracle.mjs build || exit 2

iverilog -g2012 -Wall -s tb_overlap_detector -o build/normal.vvp \
  overlap_detector_1101101.sv tb_overlap_detector.sv || exit 2
iverilog -g2012 -Wall -DBUG_OVERLAP_CLEAR -s tb_overlap_detector -o build/fault.vvp \
  overlap_detector_1101101.sv tb_overlap_detector.sv || exit 2
iverilog -g2012 -Wall -s tb_overlap_detector -o build/recovery.vvp \
  overlap_detector_1101101.sv tb_overlap_detector.sv || exit 2

vvp build/normal.vvp +STIM=build/stimulus.memh +EXPECT=build/expected.memh +CSV=results/normal.csv > results/normal.log 2>&1
normal_rc=$?
vvp build/fault.vvp +STIM=build/stimulus.memh +EXPECT=build/expected.memh +CSV=results/fault.csv > results/fault.log 2>&1
fault_rc=$?
vvp build/recovery.vvp +STIM=build/stimulus.memh +EXPECT=build/expected.memh +CSV=results/recovery.csv > results/recovery.log 2>&1
recovery_rc=$?

cat results/normal.log
cat results/fault.log
cat results/recovery.log

diff -u --label expected.csv --label normal.csv expected.csv results/normal.csv > results/normal.diff
normal_diff_rc=$?
diff -u --label expected.csv --label fault.csv expected.csv results/fault.csv > results/fault.diff
fault_diff_rc=$?
cmp -s results/fault.diff expected-fault.diff
fault_diff_cmp_rc=$?
cmp -s results/normal.csv results/recovery.csv
recovery_csv_rc=$?
cmp -s results/normal.log results/recovery.log
recovery_log_rc=$?

cat results/fault.diff
printf 'VVP_EXIT normal=%d fault=%d recovery=%d\n' "$normal_rc" "$fault_rc" "$recovery_rc"
printf 'EXPECTED_DIFF normal_diff=%d fault_diff=%d fault_reference_cmp=%d\n' "$normal_diff_rc" "$fault_diff_rc" "$fault_diff_cmp_rc"
printf 'RECOVERY_CMP csv=%d log=%d\n' "$recovery_csv_rc" "$recovery_log_rc"

if [[ $normal_rc -eq 0 && $fault_rc -eq 1 && $recovery_rc -eq 0 && \
      $normal_diff_rc -eq 0 && $fault_diff_rc -eq 1 && $fault_diff_cmp_rc -eq 0 && \
      $recovery_csv_rc -eq 0 && $recovery_log_rc -eq 0 ]]; then
  echo 'RUN_PASS all observed results match the independent oracle and recovery references'
  exit 0
fi

echo 'RUN_FAIL one or more observed results differ from the required outcomes'
exit 1
