#!/usr/bin/env bash
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT"
BUILD_DIR="$ROOT/build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
trap 'rm -rf "$BUILD_DIR"' EXIT
LOG_DIR="$ROOT/logs"
mkdir -p "$LOG_DIR"
NORMAL_LOG="$LOG_DIR/normal.log"
FAULT_LOG="$LOG_DIR/fault.log"
: > "$NORMAL_LOG"
: > "$FAULT_LOG"

iverilog -g2012 -Wall -s tb_lfsr4 -o build/normal.vvp \
    lfsr4.sv tb_lfsr4.sv

for scenario in max alt zero; do
    printf 'vvp build/normal.vvp +SCENARIO=%s\n' "$scenario" | tee -a "$NORMAL_LOG"
    vvp build/normal.vvp "+SCENARIO=$scenario" | tee -a "$NORMAL_LOG"
done

expect_line() {
    local file=$1
    local line=$2
    if ! grep -Fqx -- "$line" "$file"; then
        printf 'missing exact line in %s: %s\n' "$file" "$line" >&2
        exit 1
    fi
}

expect_line "$NORMAL_LOG" 'SUMMARY scenario=max first_repeat=15 repeat_origin=0 cycle=15 unique=15 mask=fffe space_cov_x1000=937 nonzero_cov_x1000=1000 errors=0'
expect_line "$NORMAL_LOG" 'SUMMARY scenario=alt first_repeat=8 repeat_origin=1 cycle=7 unique=8 mask=5aac space_cov_x1000=500 nonzero_cov_x1000=533 errors=0'
expect_line "$NORMAL_LOG" 'SUMMARY scenario=zero first_repeat=1 repeat_origin=0 cycle=1 unique=1 mask=0001 space_cov_x1000=62 nonzero_cov_x1000=0 errors=0'
expect_line "$NORMAL_LOG" 'TEST_PASS scenario=max checks=7 errors=0'
expect_line "$NORMAL_LOG" 'TEST_PASS scenario=alt checks=7 errors=0'
expect_line "$NORMAL_LOG" 'TEST_PASS scenario=zero checks=7 errors=0'

iverilog -g2012 -Wall -DBUG_DROP_Q3_TAP -s tb_lfsr4 \
    -o build/fault.vvp lfsr4.sv tb_lfsr4.sv

set +e
printf 'vvp build/fault.vvp +SCENARIO=max\n' | tee "$FAULT_LOG"
vvp build/fault.vvp +SCENARIO=max | tee -a "$FAULT_LOG"
fault_status=${PIPESTATUS[0]}
set -e
if [ "$fault_status" -eq 0 ]; then
    printf 'fault simulation unexpectedly returned zero\n' >&2
    exit 1
fi

expect_line "$FAULT_LOG" 'CHECK name=first_repeat actual=4 expected=15 verdict=FAIL'
expect_line "$FAULT_LOG" 'CHECK name=state_mask actual=1248 expected=fffe verdict=FAIL'
expect_line "$FAULT_LOG" 'SUMMARY scenario=max first_repeat=4 repeat_origin=0 cycle=4 unique=4 mask=1248 space_cov_x1000=250 nonzero_cov_x1000=266 errors=6'
expect_line "$FAULT_LOG" 'TEST_FAIL scenario=max errors=6'

printf 'PASS normal=max,alt,zero; expected fault vvp exit=%d; exact diagnostics matched\n' "$fault_status"
