#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$ROOT/build"
LOGS="$ROOT/logs"
mkdir -p "$BUILD" "$LOGS"

printf '%s\n' '== 1. Four-state matrix: 20 independent oracle checks =='
iverilog -g2012 -Wall -s tb_case_matrix \
    -o "$BUILD/tb_case_matrix.vvp" \
    "$ROOT/case_selectors.sv" "$ROOT/tb_case_matrix.sv" \
    2>&1 | tee "$LOGS/compile-matrix.log"
vvp "$BUILD/tb_case_matrix.vvp" "+EXPECTED=$ROOT/expected.csv" \
    2>&1 | tee "$LOGS/enumeration.log"

printf '%s\n' '== 2. Invalid tables: duplicate selectors and bad headers must be rejected =='
bash "$ROOT/test-invalid-tables.sh" 2>&1 | tee "$LOGS/invalid-tables.log"

printf '%s\n' '== 3. Negative control: uninitialized selector must be rejected =='
iverilog -g2012 -Wall -DINJECT_UNINITIALIZED -s tb_uninitialized \
    -o "$BUILD/tb_uninitialized_fault.vvp" \
    "$ROOT/case_selectors.sv" "$ROOT/tb_uninitialized.sv" \
    2>&1 | tee "$LOGS/compile-negative.log"
set +e
vvp "$BUILD/tb_uninitialized_fault.vvp" > "$LOGS/negative-control.log" 2>&1
negative_rc=$?
set -e
cat "$LOGS/negative-control.log"
if [[ $negative_rc -eq 0 ]]; then
    printf '%s\n' 'FAIL: negative control unexpectedly passed' >&2
    exit 1
fi
if ! grep -F 'FAIL: selector contains X/Z' "$LOGS/negative-control.log" >/dev/null; then
    printf '%s\n' 'FAIL: negative control exited nonzero for an unexpected reason' >&2
    exit 1
fi
printf 'NEGATIVE_CONTROL: rejected as expected (exit=%d)\n' "$negative_rc"

printf '%s\n' '== 4. Recovery: initialize selector and rerun the original check =='
iverilog -g2012 -Wall -s tb_uninitialized \
    -o "$BUILD/tb_uninitialized_recovered.vvp" \
    "$ROOT/case_selectors.sv" "$ROOT/tb_uninitialized.sv" \
    2>&1 | tee "$LOGS/compile-recovery.log"
vvp "$BUILD/tb_uninitialized_recovered.vvp" \
    2>&1 | tee "$LOGS/recovery.log"
printf '%s\n' 'ALL_CHECKS_PASS: matrix, invalid tables, negative control, and recovery'
