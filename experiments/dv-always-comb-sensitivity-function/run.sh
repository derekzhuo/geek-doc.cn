#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")"
mkdir -p build results
set -x
iverilog -V 2>&1 | tee results/iverilog_version.log
verilator --version 2>&1 | tee results/verilator_version.log

iverilog -g2012 -Wall -s tb_comb_variants -o build/fault.vvp \
    comb_variants.sv tb_comb_variants.sv 2>&1 | tee results/fault_compile.log
fault_compile_rc=${PIPESTATUS[0]}
printf 'FAULT_COMPILE_EXIT_CODE=%d\n' "$fault_compile_rc"

vvp build/fault.vvp 2>&1 | tee results/fault.log
fault_sim_rc=${PIPESTATUS[0]}
printf 'FAULT_VVP_EXIT_CODE=%d\n' "$fault_sim_rc"

iverilog -g2012 -Wall -DFIX_SENSITIVITY -s tb_comb_variants \
    -o build/recovered.vvp comb_variants.sv tb_comb_variants.sv \
    2>&1 | tee results/recovered_compile.log
recovered_compile_rc=${PIPESTATUS[0]}
printf 'RECOVERED_COMPILE_EXIT_CODE=%d\n' "$recovered_compile_rc"

vvp build/recovered.vvp 2>&1 | tee results/recovered.log
recovered_sim_rc=${PIPESTATUS[0]}
printf 'RECOVERED_VVP_EXIT_CODE=%d\n' "$recovered_sim_rc"

verilator --lint-only -Wall --top-module lint_missing lint_missing.sv \
    2>&1 | tee results/lint_fault.log
lint_fault_rc=${PIPESTATUS[0]}
printf 'LINT_FAULT_EXIT_CODE=%d\n' "$lint_fault_rc"

verilator --lint-only -Wall -DFIX_SENSITIVITY --top-module lint_missing \
    lint_missing.sv 2>&1 | tee results/lint_recovered.log
lint_recovered_rc=${PIPESTATUS[0]}
printf 'LINT_RECOVERED_EXIT_CODE=%d\n' "$lint_recovered_rc"

lint_sensitivity_count=$(grep -c 'Warning-SENSITIVITY' results/lint_fault.log)
printf 'LINT_SENSITIVITY_DIAGNOSTIC_COUNT=%d\n' "$lint_sensitivity_count"
fault_fail_count=$(grep -c '^FAIL check=' results/fault.log)
recovered_pass_count=$(grep -c '^PASS check=' results/recovered.log)
printf 'FAULT_FAIL_COUNT=%d\n' "$fault_fail_count"
printf 'RECOVERED_PASS_COUNT=%d\n' "$recovered_pass_count"
set +x

failures=0
if [[ $fault_compile_rc -ne 0 || $fault_sim_rc -ne 1 ]] || \
   ! grep -q 'TEST_SUMMARY checks=15 errors=4' results/fault.log || \
   [[ $fault_fail_count -ne 4 ]] || \
   [[ $(grep -c '^ENTER time=0 process=' results/fault.log) -ne 1 ]] || \
   [[ $(grep -c '^ENTER time=0 process=always_comb$' results/fault.log) -ne 1 ]] || \
   ! grep -q 'FAIL check=step1_explicit' results/fault.log || \
   ! grep -q 'FAIL check=step2_wildcard' results/fault.log; then
    printf 'RUN_FAIL reason=fault_contract\n'
    failures=$((failures + 1))
fi
if [[ $recovered_compile_rc -ne 0 || $recovered_sim_rc -ne 0 ]] || \
   ! grep -q 'TEST_SUMMARY checks=15 errors=0' results/recovered.log || \
   [[ $recovered_pass_count -ne 15 ]] || \
   [[ $(grep -c '^ENTER time=0 process=' results/recovered.log) -ne 2 ]] || \
   [[ $(grep -c '^ENTER time=0 process=always_comb$' results/recovered.log) -ne 1 ]] || \
   [[ $(grep -c '^ENTER time=0 process=wildcard$' results/recovered.log) -ne 1 ]]; then
    printf 'RUN_FAIL reason=recovery_contract\n'
    failures=$((failures + 1))
fi
if [[ $lint_fault_rc -ne 0 || $lint_recovered_rc -ne 0 ]]; then
    printf 'RUN_FAIL reason=lint_contract\n'
    failures=$((failures + 1))
fi
if [[ $failures -eq 0 ]]; then
    printf 'RUN_PASS fault_checks=15 fault_errors=4 recovered_checks=15 recovered_errors=0\n'
else
    printf 'RUN_FAIL assertions=%d\n' "$failures"
fi
exit "$failures"
