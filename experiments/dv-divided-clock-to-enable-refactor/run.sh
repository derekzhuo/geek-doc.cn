#!/usr/bin/env bash
set -u
set -o pipefail

cd "$(dirname "$0")"
echo "./run.sh"
rm -rf build results
mkdir -p build results

node generate_expected.mjs results || exit 80

iverilog -g2012 -Wall -s tb_pulse_refactor -o build/normal.vvp \
  pulse_dut.sv tb_pulse_refactor.sv > results/normal.compile.log 2>&1 || exit 81
iverilog -g2012 -Wall -DBUG_CE_PHASE_ZERO -s tb_pulse_refactor -o build/fault.vvp \
  pulse_dut.sv tb_pulse_refactor.sv > results/fault.compile.log 2>&1 || exit 82

vvp build/normal.vvp +RUN=normal +CSV=results/normal.csv \
  +EXPECTED=results/expected.mem +VCD=results/normal.vcd > results/normal.sim.log 2>&1
normal_rc=$?
printf '%s\n' "${normal_rc}" > results/normal.exit
vvp build/fault.vvp +RUN=fault +CSV=results/fault.csv \
  +EXPECTED=results/expected.mem +VCD=results/fault.vcd > results/fault.sim.log 2>&1
fault_rc=$?
printf '%s\n' "${fault_rc}" > results/fault.exit
vvp build/normal.vvp +RUN=recovery +CSV=results/recovery.csv \
  +EXPECTED=results/expected.mem +VCD=results/recovery.vcd > results/recovery.sim.log 2>&1
recovery_rc=$?
printf '%s\n' "${recovery_rc}" > results/recovery.exit

for name in normal fault recovery; do
  echo "===== RAW VVP LOG: ${name} ====="
  cat "results/${name}.sim.log"
done
echo "RAW_VVP_EXIT normal=${normal_rc} fault=${fault_rc} recovery=${recovery_rc}"
if [[ ${normal_rc} -ne 0 || ${fault_rc} -ne 1 || ${recovery_rc} -ne 0 ]]; then
  echo "REGRESSION_FAIL unexpected raw vvp exit sequence"
  exit 83
fi

node validate_results.mjs results || exit 84

for name in expected normal fault recovery; do
  echo "===== COMPLETE CSV: ${name}.csv ====="
  cat "results/${name}.csv"
done

for name in normal_div normal_ce fault_div recovery_div recovery_ce; do
  echo "===== EXPECTED DIFF: ${name} ====="
  diff -u results/expected.csv "results/${name}.actual.csv"
  rc=$?
  if [[ ${rc} -ne 0 ]]; then
    echo "REGRESSION_FAIL unexpected diff for ${name}"
    exit 85
  fi
  echo "EXPECTED_DIFF name=${name} differences=0"
done

echo "===== EXPECTED DIFF: fault_ce ====="
diff -u results/expected.csv results/fault_ce.actual.csv
fault_diff_rc=$?
if [[ ${fault_diff_rc} -ne 1 ]]; then
  echo "REGRESSION_FAIL fault_ce did not produce a content diff"
  exit 86
fi

echo "===== RECOVERY CMP ====="
cmp results/normal.csv results/recovery.csv
cmp_rc=$?
if [[ ${cmp_rc} -ne 0 ]]; then
  echo "REGRESSION_FAIL recovery CSV is not byte-identical"
  exit 87
fi
echo "RECOVERY_CMP normal.csv recovery.csv identical=yes"

echo "REGRESSION_PASS raw_vvp=0/1/0 cycles=24 normal_errors=0 fault_ce_errors=12 recovery_errors=0"
rm -rf build
echo "CLEANUP build removed; CSV, logs, exit codes and VCD retained in results"
