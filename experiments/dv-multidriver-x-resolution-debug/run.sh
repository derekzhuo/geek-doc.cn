#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
PATH="/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"

rm -rf build results
mkdir -p build results
{
  printf 'RUN_ID=%s\n' "$RUN_ID"
  printf 'DATE_UTC=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf 'HOST=%s\n' "$(uname -srm)"
  iverilog -V 2>&1 | grep '^Icarus Verilog version'
  verilator --version
  node --version
} | tee results/run_manifest.txt

run_zero() {
  local name="$1"
  shift
  printf 'CMD[%s]=' "$name" | tee "results/$name.log"
  printf '%q ' "$@" | tee -a "results/$name.log"
  printf '\n' | tee -a "results/$name.log"
  set +e
  "$@" 2>&1 | tee -a "results/$name.log"
  local rc=${PIPESTATUS[0]}
  set -e
  printf 'EXIT[%s]=%s\n' "$name" "$rc" | tee -a "results/$name.log"
  if [ "$rc" -ne 0 ]; then
    printf 'UNEXPECTED_FAILURE name=%s rc=%s\n' "$name" "$rc"
    exit "$rc"
  fi
}

run_nonzero() {
  local name="$1"
  shift
  printf 'CMD[%s]=' "$name" | tee "results/$name.log"
  printf '%q ' "$@" | tee -a "results/$name.log"
  printf '\n' | tee -a "results/$name.log"
  set +e
  "$@" 2>&1 | tee -a "results/$name.log"
  local rc=${PIPESTATUS[0]}
  set -e
  printf 'EXIT[%s]=%s expected=nonzero\n' "$name" "$rc" | tee -a "results/$name.log"
  if [ "$rc" -eq 0 ]; then
    printf 'MISSING_EXPECTED_FAILURE name=%s\n' "$name"
    exit 1
  fi
}

run_zero normal_compile iverilog -g2012 -Wall -s functional_tb -o build/normal.vvp rtl/normal_dut.sv tb/functional_tb.sv
run_zero normal_sim vvp build/normal.vvp "+RUN_ID=$RUN_ID" +CSV=results/normal.csv +MODE=normal
run_zero fault_compile iverilog -g2012 -Wall -s fault_tb -o build/fault.vvp rtl/fault_dut.sv tb/fault_tb.sv
run_zero fault_sim vvp build/fault.vvp "+RUN_ID=$RUN_ID" +CSV=results/fault.csv
run_zero resolution_compile iverilog -g2012 -Wall -s resolution_tb -o build/resolution.vvp tb/resolution_tb.sv
run_zero resolution_sim vvp build/resolution.vvp "+RUN_ID=$RUN_ID" +CSV=results/resolution.csv
run_zero recovery_compile iverilog -g2012 -Wall -DRECOVERED -s functional_tb -o build/recovery.vvp rtl/recovered_dut.sv tb/functional_tb.sv
run_zero recovery_sim vvp build/recovery.vvp "+RUN_ID=$RUN_ID" +CSV=results/recovery.csv +MODE=recovered
run_zero recovery_cmp cmp results/normal.csv results/recovery.csv
run_zero fault_wire_lint verilator --lint-only -Wall -Wno-DECLFILENAME --top-module fault_dut rtl/fault_dut.sv
run_nonzero logic_variable_iverilog iverilog -g2012 -Wall -s logic_variable_bad -o build/logic_variable_bad.vvp rtl/logic_variable_bad.sv
run_nonzero logic_variable_verilator verilator --lint-only -Wall -Wno-DECLFILENAME --top-module logic_variable_bad rtl/logic_variable_bad.sv
run_zero verilator_twostate_compile verilator --cc --exe --build -Wall -Wno-DECLFILENAME --Mdir build/obj_twostate --top-module fault_dut -o "$ROOT/build/twostate_sim" rtl/fault_dut.sv sim_main.cpp
run_zero verilator_twostate_run "$ROOT/build/twostate_sim"
run_zero independent_check node validate_results.mjs results "$RUN_ID"
run_zero negative_controls node validate_results.mjs --self-test results "$RUN_ID"
printf 'RUN_PASS run_id=%s normal=4 fault=4 recovery=4 resolution=17 conflicts=2 negative_controls=6\n' "$RUN_ID"
