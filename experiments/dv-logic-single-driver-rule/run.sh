#!/usr/bin/env bash
set -u
set -o pipefail

cd "$(dirname "$0")"
mkdir -p build results
rm -rf build/verilator_*

failures=0
run_expect() {
  local name="$1"
  local expectation="$2"
  shift 2
  printf '\nCMD[%s]:' "$name"
  printf ' %q' "$@"
  printf '\n'
  set -x
  "$@" >"results/${name}.log" 2>&1
  local rc=$?
  set +x
  printf '%s\n' "$rc" >"results/${name}.exit"
  while IFS= read -r line || [[ -n "$line" ]]; do
    printf '%s\n' "$line"
  done <"results/${name}.log"
  printf 'EXIT[%s]=%d expected=%s\n' "$name" "$rc" "$expectation"
  if [[ "$expectation" == zero && "$rc" -ne 0 ]]; then
    failures=$((failures + 1))
  elif [[ "$expectation" == nonzero && "$rc" -eq 0 ]]; then
    failures=$((failures + 1))
  fi
}

printf 'EXPERIMENT logic_single_driver_rule date=2026-12-01\n'
printf 'HOST arch=%s macos=%s\n' "$(uname -m)" "$(sw_vers -productVersion)"
verilator --version
node --version
iverilog -V 2>&1

for top in single_cont single_proc dual_wire_logic; do
  run_expect "iverilog_${top}" zero \
    iverilog -g2012 -Wall -s "$top" -o "build/iverilog_${top}.vvp" driver_variants.sv
  run_expect "verilator_${top}" zero \
    verilator --lint-only -Wall -Wno-DECLFILENAME --top-module "$top" driver_variants.sv
done

run_expect iverilog_dual_cont nonzero \
  iverilog -g2012 -Wall -DINJECT_DUAL_CONT -s dual_cont -o build/iverilog_dual_cont.vvp driver_variants.sv
run_expect verilator_dual_cont nonzero \
  verilator --lint-only -Wall -Wno-DECLFILENAME -DINJECT_DUAL_CONT --top-module dual_cont driver_variants.sv
run_expect iverilog_mixed_cont_proc nonzero \
  iverilog -g2012 -Wall -DINJECT_MIXED -s mixed_cont_proc -o build/iverilog_mixed_cont_proc.vvp driver_variants.sv
run_expect verilator_mixed_cont_proc nonzero \
  verilator --lint-only -Wall -Wno-DECLFILENAME -DINJECT_MIXED --top-module mixed_cont_proc driver_variants.sv

run_expect iverilog_baseline_compile zero \
  iverilog -g2012 -Wall -s tb_single_driver -o build/iverilog_baseline.vvp driver_variants.sv tb_single_driver.sv
run_expect iverilog_baseline_run zero \
  vvp build/iverilog_baseline.vvp +CSV=results/single_driver.csv +VCD=results/single_driver.vcd
run_expect verilator_baseline_compile zero \
  verilator --cc --exe --build --trace --x-initial 0 -Wall -Wno-DECLFILENAME -Wno-UNDRIVEN \
    --top-module verilator_baseline_wrapper --Mdir build/verilator_baseline \
    driver_variants.sv verilator_wrappers.sv verilator_baseline_main.cpp
run_expect verilator_baseline_run zero \
  build/verilator_baseline/Vverilator_baseline_wrapper +CSV=results/verilator_single_driver.csv +VCD=results/verilator_single_driver.vcd

for recovered in dual mixed; do
  run_expect "iverilog_recovered_${recovered}_compile" zero \
    iverilog -g2012 -Wall -s tb_recovered -o "build/iverilog_recovered_${recovered}.vvp" driver_variants.sv tb_recovered.sv
  run_expect "iverilog_recovered_${recovered}_run" zero \
    vvp "build/iverilog_recovered_${recovered}.vvp" "+CSV=results/recovered_${recovered}.csv" "+VCD=results/recovered_${recovered}.vcd"
  run_expect "verilator_recovered_${recovered}_compile" zero \
    verilator --cc --exe --build --trace --x-initial 0 -Wall -Wno-DECLFILENAME \
      --top-module verilator_recovered_wrapper --Mdir "build/verilator_recovered_${recovered}" \
      driver_variants.sv verilator_wrappers.sv verilator_recovered_main.cpp
  run_expect "verilator_recovered_${recovered}_run" zero \
    "build/verilator_recovered_${recovered}/Vverilator_recovered_wrapper" "+CSV=results/verilator_recovered_${recovered}.csv" "+VCD=results/verilator_recovered_${recovered}.vcd"
done

printf '\nREFERENCE_CHECK: node validate_results.mjs results\n'
node validate_results.mjs results
validation_rc=$?
printf 'EXIT[validation]=%d\n' "$validation_rc"
failures=$((failures + validation_rc))

printf 'RESULT_SUMMARY unexpected_exit_or_validation_failures=%d\n' "$failures"
if [[ "$failures" -ne 0 ]]; then
  printf 'RUN_FAIL\n'
  exit 1
fi
printf 'RUN_PASS\n'
