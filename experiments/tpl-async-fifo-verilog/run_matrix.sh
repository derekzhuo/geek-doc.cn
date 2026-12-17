#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p build/matrix results
exec > >(tee results/matrix.log) 2>&1

valid_count=0
rejected_count=0

run_valid() {
    local name="$1"
    local width="$2"
    local depth="$3"
    local vvp_file="build/matrix/${name}.vvp"
    local log_file="build/matrix/${name}.log"

    iverilog -g2012 -o "$vvp_file" \
        -Ptb_async_fifo.WIDTH="$width" \
        -Ptb_async_fifo.DEPTH="$depth" \
        tb_async_fifo.v async_fifo.v
    vvp "$vvp_file" >"$log_file" 2>&1
    if ! grep -q 'TEST PASSED: 0 errors' "$log_file"; then
        printf 'FAIL %s; see %s\n' "$name" "$log_file" >&2
        return 1
    fi
    local check_count
    check_count=$(grep -c '^\[OK\]' "$log_file")
    if [[ "$check_count" -ne 8 ]]; then
        printf 'FAIL %s: expected 8 OK checks, got %s\n' "$name" "$check_count" >&2
        return 1
    fi
    valid_count=$((valid_count + 1))
    printf 'PASS WIDTH=%0d DEPTH=%0d %s checks\n' \
        "$width" "$depth" "$check_count"
}

for width in 8 16 32; do
    for depth in 4 16 64; do
        run_valid "w${width}_d${depth}" "$width" "$depth"
    done
done
run_valid "w1_d16" 1 16
run_valid "w8_d256" 8 256

run_rejected_config() {
    local name="$1"
    local expected="$2"
    shift 2
    local vvp_file="build/matrix/invalid_${name}.vvp"
    local log_file="build/matrix/invalid_${name}.log"

    iverilog -g2012 -o "$vvp_file" "$@" \
        tb_async_fifo.v async_fifo.v
    if vvp "$vvp_file" >"$log_file" 2>&1; then
        printf 'UNEXPECTED PASS invalid %s\n' "$name" >&2
        return 1
    fi
    if ! grep -Fq "$expected" "$log_file"; then
        printf 'WRONG REASON %s: expected: %s\n' "$name" "$expected" >&2
        grep -E 'FATAL:|ERROR:' "$log_file" >&2 || true
        return 1
    fi
    rejected_count=$((rejected_count + 1))
    printf 'REJECT %s: %s\n' "$name" "$expected"
}

run_rejected_config depth3 'DEPTH must be a power of two and at least 4' \
    -Ptb_async_fifo.DEPTH=3
run_rejected_config depth5 'DEPTH must be a power of two and at least 4' \
    -Ptb_async_fifo.DEPTH=5
run_rejected_config aw_mismatch 'AW must equal $clog2(DEPTH)' \
    -Ptb_async_fifo.DEPTH=16 -Ptb_async_fifo.AW=3

printf 'MATRIX PASSED: %d valid configurations; %d invalid configurations rejected\n' \
    "$valid_count" "$rejected_count"
