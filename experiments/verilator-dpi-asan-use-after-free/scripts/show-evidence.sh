#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

printf '%s\n' '=== ACCESS: READ after transaction_release ==='
awk '/ERROR: AddressSanitizer/{show=1} /freed by thread T0 here:/{show=0} show' \
    "$ROOT/results/buggy-asan.log" | head -n 18
printf '%s\n' '=== FREED BY / ALLOCATED BY ==='
awk '/freed by thread T0 here:/{show=1} /SUMMARY: AddressSanitizer/{show=0} show' \
    "$ROOT/results/buggy-asan.log" | grep -E \
    'freed by|previously allocated by|#[0-9]+ .*(operator delete|operator new|transaction_release|transaction_create)'
printf '%s\n' '=== FIXED: SAME VECTOR ==='
grep -E 'DPI_RELEASE_END|CALLBACK_READ|SV_AFTER_LATE_CALLBACK|FIXED_VECTOR_PASS|\[exit_code\]' \
    "$ROOT/results/fixed-asan.log"
printf '%s\n' '=== VERIFY SUMMARY ==='
tail -n 2 "$ROOT/results/verify.log"
