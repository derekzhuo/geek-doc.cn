#!/usr/bin/env bash
set -u
set -o pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT" || exit 2
rm -rf build
mkdir -p build results
: > results/status.env

run_case() {
    local name="$1"
    local define="$2"
    local upper
    upper="$(printf '%s' "$name" | tr '[:lower:]' '[:upper:]')"
    iverilog -g2012 -Wall $define -s tb_sequential_swap_pipe \
        -o "build/$name.vvp" sequential_swap_pipe.sv tb_sequential_swap_pipe.sv || return 2
    vvp "build/$name.vvp" > "results/$name.trace" 2>&1
    local vvp_status=$?
    printf '%s_VVP=%s\n' "$upper" "$vvp_status" >> results/status.env
    printf 'RAW_%s_VVP_EXIT=%s\n' "$upper" "$vvp_status"
    python3 check_trace.py "results/$name.trace" "$name" > "results/$name.check" 2>&1
    local check_status=$?
    printf '%s_CHECK=%s\n' "$upper" "$check_status" >> results/status.env
    cat "results/$name.check"
    printf 'RAW_%s_CHECK_EXIT=%s\n' "$upper" "$check_status"
}

run_case normal "" || exit 2
run_case fault "-DBUG_BLOCKING_ORDER" || exit 2
run_case recovery "" || exit 2
python3 audit_results.py
audit_status=$?
rm -rf build
if [ "$audit_status" -ne 0 ]; then
    exit "$audit_status"
fi
printf 'RUN_PASS normal_check=0 fault_check=1 recovery_check=0 cycles=12 fields=48 fault_errors=22\n'
