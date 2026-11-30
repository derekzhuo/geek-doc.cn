#!/usr/bin/env bash
set -o pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
CASE_NAME=$1
STYLE=$2
EXPECTATION=$3
LINT_EXPECT=$4
shift 4
DEFINES=("$@")
if [[ "$STYLE" == "named" ]]; then
    DEFINES+=("-DCONNECTION_NAMED")
fi
CASE_RUN_ID="${RUN_ID}-${CASE_NAME}"
mkdir -p "$ROOT/build" "$ROOT/results"
LINT_LOG="$ROOT/results/${CASE_NAME}_lint.log"
SIM_LOG="$ROOT/results/${CASE_NAME}_sim.log"
COMPILE_LOG="$ROOT/results/${CASE_NAME}_compile.log"
rm -f "$LINT_LOG" "$SIM_LOG" "$COMPILE_LOG" "$ROOT/build/${CASE_NAME}.vvp"

printf 'CASE_BEGIN case=%s style=%s expectation=%s run_id=%s\n' "$CASE_NAME" "$STYLE" "$EXPECTATION" "$CASE_RUN_ID"
printf 'LINT_CMD verilator --lint-only -Wall --timing --top-module tb_scale_gate %s rtl/scale_gate.sv tb/tb_scale_gate.sv\n' "${DEFINES[*]}"
verilator --lint-only -Wall --timing --top-module tb_scale_gate \
    "${DEFINES[@]}" "$ROOT/rtl/scale_gate.sv" "$ROOT/tb/tb_scale_gate.sv" \
    >"$LINT_LOG" 2>&1
LINT_RC=$?
printf 'LINT_EXIT case=%s rc=%d\n' "$CASE_NAME" "$LINT_RC"
if [[ -s "$LINT_LOG" ]]; then
    while IFS= read -r line; do printf 'LINT %s\n' "$line"; done < "$LINT_LOG"
fi

printf 'COMPILE_CMD iverilog -g2012 -Wall -s tb_scale_gate %s rtl/scale_gate.sv tb/tb_scale_gate.sv\n' "${DEFINES[*]}"
iverilog -g2012 -Wall -s tb_scale_gate "${DEFINES[@]}" \
    -o "$ROOT/build/${CASE_NAME}.vvp" \
    "$ROOT/rtl/scale_gate.sv" "$ROOT/tb/tb_scale_gate.sv" \
    >"$COMPILE_LOG" 2>&1
COMPILE_RC=$?
printf 'COMPILE_EXIT case=%s rc=%d\n' "$CASE_NAME" "$COMPILE_RC"
if [[ -s "$COMPILE_LOG" ]]; then
    while IFS= read -r line; do printf 'COMPILE %s\n' "$line"; done < "$COMPILE_LOG"
fi

lint_ok=0
if [[ "$LINT_EXPECT" == "pass" && "$LINT_RC" -eq 0 ]]; then lint_ok=1; fi
if [[ "$LINT_EXPECT" == "fail" && "$LINT_RC" -ne 0 ]]; then lint_ok=1; fi

if [[ "$EXPECTATION" == "compile_fault" ]]; then
    if [[ "$lint_ok" -eq 1 && "$COMPILE_RC" -ne 0 ]]; then
        printf 'CASE_EXIT case=%s rc=1 expected=compile_failure\n' "$CASE_NAME"
        exit 1
    fi
    printf 'CASE_EXIT case=%s rc=2 reason=compile_fault_contract_not_met\n' "$CASE_NAME"
    exit 2
fi

if [[ "$COMPILE_RC" -ne 0 ]]; then
    printf 'CASE_EXIT case=%s rc=2 reason=unexpected_compile_failure\n' "$CASE_NAME"
    exit 2
fi
vvp "$ROOT/build/${CASE_NAME}.vvp" "+RUN_ID=${CASE_RUN_ID}" "+CASE_ID=${CASE_NAME}" \
    >"$SIM_LOG" 2>&1
SIM_RC=$?
printf 'SIM_EXIT case=%s rc=%d\n' "$CASE_NAME" "$SIM_RC"
if [[ "$SIM_RC" -ne 0 || ! -s "$SIM_LOG" ]]; then
    printf 'CASE_EXIT case=%s rc=2 reason=simulation_or_empty_log\n' "$CASE_NAME"
    exit 2
fi

node "$ROOT/verify.mjs" "$SIM_LOG" "$CASE_NAME" "$CASE_RUN_ID"
VERIFY_RC=$?
printf 'VERIFY_EXIT case=%s rc=%d\n' "$CASE_NAME" "$VERIFY_RC"
if [[ "$lint_ok" -ne 1 ]]; then
    printf 'CASE_EXIT case=%s rc=2 reason=lint_expectation_not_met\n' "$CASE_NAME"
    exit 2
fi
if [[ "$EXPECTATION" == "functional_fault" ]]; then
    if [[ "$VERIFY_RC" -eq 1 ]]; then
        printf 'CASE_EXIT case=%s rc=1 expected=functional_failure\n' "$CASE_NAME"
        exit 1
    fi
    printf 'CASE_EXIT case=%s rc=2 reason=functional_fault_contract_not_met\n' "$CASE_NAME"
    exit 2
fi
if [[ "$VERIFY_RC" -eq 0 ]]; then
    printf 'CASE_EXIT case=%s rc=0\n' "$CASE_NAME"
    exit 0
fi
printf 'CASE_EXIT case=%s rc=1 reason=unexpected_functional_failure\n' "$CASE_NAME"
exit 1
