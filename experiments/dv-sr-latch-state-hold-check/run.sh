#!/usr/bin/env bash
set -u
set -o pipefail

mkdir -p build results

printf '%s\n' '$ iverilog -g2012 -Wall -s tb_sr_latch -o build/normal.vvp sr_latch.v tb_sr_latch.sv'
iverilog -g2012 -Wall -s tb_sr_latch -o build/normal.vvp sr_latch.v tb_sr_latch.sv
normal_compile_rc=$?
if [[ $normal_compile_rc -ne 0 ]]; then
    printf 'NORMAL_COMPILE_EXIT=%d\n' "$normal_compile_rc"
    exit "$normal_compile_rc"
fi

printf '%s\n' '$ vvp build/normal.vvp +vcd=results/normal.vcd'
vvp build/normal.vvp +vcd=results/normal.vcd 2>&1 | tee results/normal.log
normal_rc=${PIPESTATUS[0]}
printf 'NORMAL_EXIT=%d\n\n' "$normal_rc"

printf '%s\n' '$ iverilog -g2012 -Wall -DFAULT_QN_STUCK -s tb_sr_latch -o build/fault.vvp sr_latch.v tb_sr_latch.sv'
iverilog -g2012 -Wall -DFAULT_QN_STUCK -s tb_sr_latch -o build/fault.vvp sr_latch.v tb_sr_latch.sv
fault_compile_rc=$?
if [[ $fault_compile_rc -ne 0 ]]; then
    printf 'FAULT_COMPILE_EXIT=%d\n' "$fault_compile_rc"
    exit "$fault_compile_rc"
fi

printf '%s\n' '$ vvp build/fault.vvp +vcd=results/fault.vcd'
vvp build/fault.vvp +vcd=results/fault.vcd 2>&1 | tee results/fault.log
fault_rc=${PIPESTATUS[0]}
printf 'FAULT_EXIT=%d\n' "$fault_rc"

{
    printf 'NORMAL_COMPILE_EXIT=%d\n' "$normal_compile_rc"
    printf 'NORMAL_EXIT=%d\n' "$normal_rc"
    printf 'FAULT_COMPILE_EXIT=%d\n' "$fault_compile_rc"
    printf 'FAULT_EXIT=%d\n' "$fault_rc"
} > results/exit_codes.txt

if [[ $normal_rc -eq 0 && $fault_rc -eq 1 ]]; then
    printf '%s\n' 'REGRESSION_PASS normal exited 0; injected fault exited 1 as expected'
    exit 0
fi

printf 'REGRESSION_FAIL normal=%d fault=%d; expected 0 and 1\n' "$normal_rc" "$fault_rc"
exit 1
