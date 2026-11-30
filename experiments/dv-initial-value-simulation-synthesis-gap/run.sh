#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT" || exit 1
rm -rf build results
mkdir -p build results
START_EPOCH="$(date +%s)"
RUN_ID="run-${START_EPOCH}-$$"
RESULT="$ROOT/results/run1.log"
exec > >(tee "$RESULT") 2>&1

printf 'EXPERIMENT initial-value-simulation-synthesis-gap\n'
printf 'RUN_ID %s\n' "$RUN_ID"
printf 'START_EPOCH %s\n' "$START_EPOCH"
printf 'HOST_ARCH %s\n' "$(uname -m)"
printf 'HOST_OS %s\n' "$(sw_vers -productVersion 2>/dev/null || uname -s)"
iverilog -V | head -n 1
yosys -V
python3 --version

fail() {
    printf 'RUN_FAIL reason=%s\n' "$1"
    exit 1
}

run_required() {
    local label="$1"
    shift
    printf 'CMD label=%s' "$label"
    printf ' %q' "$@"
    printf '\n'
    "$@"
    local rc=$?
    printf 'RAW_EXIT label=%s rc=%d\n' "$label" "$rc"
    if [ "$rc" -ne 0 ]; then
        fail "$label"
    fi
}

run_required checker_negative_selftest python3 check_trace.py --self-test

run_required compile_normal iverilog -g2012 -Wall -s tb_initial_value \
    -o build/normal.vvp initial_value.sv reset_value.sv tb_initial_value.sv
run_required simulate_normal vvp build/normal.vvp "+RUN_ID=$RUN_ID"
# vvp writes stdout, so preserve a separate trace without a pipeline hiding its status.
vvp build/normal.vvp "+RUN_ID=$RUN_ID" > build/normal.trace 2>&1
NORMAL_VVP_RC=$?
printf 'RAW_EXIT label=normal_trace_vvp rc=%d\n' "$NORMAL_VVP_RC"
[ "$NORMAL_VVP_RC" -eq 0 ] || fail normal_trace_vvp
run_required check_normal python3 check_trace.py --trace build/normal.trace \
    --run-id "$RUN_ID" --not-before "$START_EPOCH" --label normal

run_required synth_initial yosys -l build/yosys-initial.log -p \
    'read_verilog -sv initial_value.sv; hierarchy -top initial_value; proc; opt; write_json build/initial.json; stat'
run_required check_initial_json python3 check_netlist.py build/initial.json 1 initial
run_required synth_reset yosys -l build/yosys-reset.log -p \
    'read_verilog -sv reset_value.sv; hierarchy -top reset_value; proc; opt; write_json build/reset.json; stat'
run_required check_reset_json python3 check_netlist.py build/reset.json NONE reset

run_required make_mutants python3 make_mutants.py

run_required compile_mutant_initial iverilog -g2012 -Wall -s tb_initial_value \
    -o build/mutant_initial.vvp build/mutant_initial.sv reset_value.sv tb_initial_value.sv
vvp build/mutant_initial.vvp "+RUN_ID=$RUN_ID" > build/mutant_initial.trace 2>&1
MUTANT_INITIAL_VVP_RC=$?
printf 'RAW_EXIT label=mutant_initial_vvp rc=%d\n' "$MUTANT_INITIAL_VVP_RC"
[ "$MUTANT_INITIAL_VVP_RC" -eq 0 ] || fail mutant_initial_vvp
python3 check_trace.py --trace build/mutant_initial.trace --run-id "$RUN_ID" \
    --not-before "$START_EPOCH" --label mutant_initial
MUTANT_INITIAL_CHECK_RC=$?
printf 'RAW_EXIT label=mutant_initial_checker rc=%d\n' "$MUTANT_INITIAL_CHECK_RC"
[ "$MUTANT_INITIAL_CHECK_RC" -ne 0 ] || fail mutant_initial_escaped

run_required compile_mutant_reset iverilog -g2012 -Wall -s tb_initial_value \
    -o build/mutant_reset.vvp initial_value.sv build/mutant_reset.sv tb_initial_value.sv
vvp build/mutant_reset.vvp "+RUN_ID=$RUN_ID" > build/mutant_reset.trace 2>&1
MUTANT_RESET_VVP_RC=$?
printf 'RAW_EXIT label=mutant_reset_vvp rc=%d\n' "$MUTANT_RESET_VVP_RC"
[ "$MUTANT_RESET_VVP_RC" -eq 0 ] || fail mutant_reset_vvp
python3 check_trace.py --trace build/mutant_reset.trace --run-id "$RUN_ID" \
    --not-before "$START_EPOCH" --label mutant_reset
MUTANT_RESET_CHECK_RC=$?
printf 'RAW_EXIT label=mutant_reset_checker rc=%d\n' "$MUTANT_RESET_CHECK_RC"
[ "$MUTANT_RESET_CHECK_RC" -ne 0 ] || fail mutant_reset_escaped

# Recovery recompiles only the original sources and creates a fresh trace.
run_required compile_recovery iverilog -g2012 -Wall -s tb_initial_value \
    -o build/recovery.vvp initial_value.sv reset_value.sv tb_initial_value.sv
vvp build/recovery.vvp "+RUN_ID=$RUN_ID" > build/recovery.trace 2>&1
RECOVERY_VVP_RC=$?
printf 'RAW_EXIT label=recovery_vvp rc=%d\n' "$RECOVERY_VVP_RC"
[ "$RECOVERY_VVP_RC" -eq 0 ] || fail recovery_vvp
run_required check_recovery python3 check_trace.py --trace build/recovery.trace \
    --run-id "$RUN_ID" --not-before "$START_EPOCH" --label recovery

printf 'MUTATION_RESULTS initial_checker=%d reset_checker=%d\n' \
    "$MUTANT_INITIAL_CHECK_RC" "$MUTANT_RESET_CHECK_RC"
printf 'RUN_PASS normal_vvp=%d normal_checker=0 recovery_vvp=%d recovery_checker=0 initial_checker=%d reset_checker=%d\n' \
    "$NORMAL_VVP_RC" "$RECOVERY_VVP_RC" "$MUTANT_INITIAL_CHECK_RC" "$MUTANT_RESET_CHECK_RC"
exit 0
