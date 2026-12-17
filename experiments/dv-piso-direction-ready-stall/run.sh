#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p build results
exec > >(tee results/run.log) 2>&1

seeds=(193a74bd 12345678 deadbeef)
normal_count=0

for dir in 0 1; do
    vvp_file="build/piso_dir${dir}.vvp"
    iverilog -g2012 -Wall -s tb_piso_stream \
        -Ptb_piso_stream.LSB_FIRST="$dir" \
        -o "$vvp_file" rtl/piso_stream.sv tb/tb_piso_stream.sv

    for seed in "${seeds[@]}"; do
        log_file="results/normal_dir${dir}_${seed}.log"
        vvp "$vvp_file" "+SEED=$seed" >"$log_file" 2>&1
        grep -q 'RESULT PASS' "$log_file"
        normal_count=$((normal_count + 1))
        printf 'PASS LSB_FIRST=%s SEED=%s ' "$dir" "$seed"
        grep '^SUMMARY' "$log_file"
    done
done

for fault in 1 2; do
    vvp_file="build/piso_fault${fault}.vvp"
    log_file="results/fault${fault}.log"
    iverilog -g2012 -Wall -s tb_piso_stream \
        -Ptb_piso_stream.FAULT_MODE="$fault" \
        -o "$vvp_file" rtl/piso_stream.sv tb/tb_piso_stream.sv

    if vvp "$vvp_file" +SEED=193a74bd >"$log_file" 2>&1; then
        printf 'FAULT_MODE=%s unexpectedly passed\n' "$fault" >&2
        exit 1
    fi
    grep -q 'RESULT FAIL errors=' "$log_file"
    if [[ "$fault" -eq 1 ]]; then
        grep -q 'output changed while out_valid && !out_ready' "$log_file"
    else
        grep -q 'serial bit mismatch' "$log_file"
    fi
    printf 'REJECT FAULT_MODE=%s ' "$fault"
    grep '^SUMMARY' "$log_file"
done

printf 'MATRIX PASSED: %d normal runs; 2 injected faults rejected\n' "$normal_count"
