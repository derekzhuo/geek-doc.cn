#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

mkdir -p build results

{
    printf '$ bash run.sh\n'
    printf 'DATE %s\n' "$(date +%F)"
    printf 'PLATFORM %s\n' "$(uname -s -m)"
    iverilog_version="$(iverilog -V 2>&1)"
    printf '%s\n' "${iverilog_version%%$'\n'*}"

    iverilog -g2012 -Wall -s tb_handshake \
        -o build/handshake.vvp rtl/pulse_sync.sv tb/tb_handshake.sv
    iverilog -g2012 -Wall -s tb_width -Ptb_width.B_PERIOD_NS=40 \
        -o build/width.vvp rtl/pulse_sync.sv tb/tb_width.sv

    for b in 20 30 40; do
        iverilog -g2012 -Wall -s tb_matrix \
            -Ptb_matrix.B_PERIOD_NS="$b" \
            -o "build/matrix-${b}.vvp" rtl/pulse_sync.sv tb/tb_matrix.sv
    done

    for b in 20 30 40; do
        for gap in 2 8 20; do
            printf '\nRUN matrix B_period=%sns gap=%sA_cycles\n' "$b" "$gap"
            vvp "build/matrix-${b}.vvp" "+GAP_A_CYCLES=${gap}"
        done
    done

    printf '\nRUN dense toggle B_period=40ns gap=10ns pulses=12\n'
    vvp build/matrix-40.vvp +GAP_A_CYCLES=1 +N_PULSES=12

    for phase in 1 4 7 10 13 16 19 22; do
        printf '\nRUN width phase=%sns\n' "$phase"
        vvp build/width.vvp "+PHASE_NS=${phase}"
    done

    printf '\nRUN handshake B_period=40ns\n'
    vvp build/handshake.vvp
} 2>&1 | tee results/run.log

python3 check_results.py results/run.log | tee results/check.log
