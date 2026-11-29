#!/usr/bin/env bash
set -o pipefail
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT" || exit 1
mkdir -p build results
: > results/summary.csv
printf '%s\n' 'variant,lint_exit,structure_exit,simulation_exit' >> results/summary.csv
regression_errors=0

run_logged() {
    local logfile=$1
    shift
    "$@" >"$logfile" 2>&1
    local rc=$?
    cat "$logfile"
    return "$rc"
}

check_rc() {
    local kind=$1 variant=$2 actual=$3 expected=$4
    printf '%s variant=%s exit_code=%d expected=%d\n' "$kind" "$variant" "$actual" "$expected"
    if [ "$actual" -ne "$expected" ]; then
        regression_errors=$((regression_errors + 1))
    fi
}

check_marker() {
    local logfile=$1 marker=$2
    if ! grep -Fqx "$marker" "$logfile"; then
        printf 'MISSING_MARKER file=%s marker=%s\n' "$logfile" "$marker"
        regression_errors=$((regression_errors + 1))
    fi
}

check_expected_log() {
    local variant=$1
    if ! diff -u "expected/$variant.sim.log" "results/$variant.sim.log"; then
        printf 'SIMULATION_ORACLE_MISMATCH variant=%s\n' "$variant"
        regression_errors=$((regression_errors + 1))
    fi
}

printf 'HOST arch=%s macos=%s\n' "$(uname -m)" "$(sw_vers -productVersion)"
printf 'TOOL '
docker run --rm geek-eda:0.2 verilator --version
printf 'TOOL '
iverilog -V 2>&1 | python3 -c 'import sys; print(sys.stdin.readline().strip())'

for variant in correct buffer xor enable repaired; do
    rtl="rtl/$variant.sv"
    model_args=()
    expected_lint=0
    expected_structure=0
    expected_sim=0
    sim_marker="TEST_PASS checks=14 errors=0"
    structure_marker="STRUCT_RESULT variant=$variant status=PASS failures=0"

    case "$variant" in
        buffer)
            expected_structure=1
            structure_marker="STRUCT_RESULT variant=buffer status=FAIL failures=1"
            ;;
        xor)
            expected_structure=1
            expected_sim=1
            sim_marker="TEST_FAIL checks=14 errors=14"
            structure_marker="STRUCT_RESULT variant=xor status=FAIL failures=1"
            ;;
        enable)
            model_args=(-DENABLE_MODEL)
            expected_structure=2
            structure_marker="STRUCT_RESULT variant=enable status=REVIEW failures=0"
            ;;
        repaired)
            rtl="rtl/correct.sv"
            ;;
    esac

    printf '\n=== VARIANT %s source=%s ===\n' "$variant" "$rtl"
    run_logged "results/$variant.lint.log" docker run --rm -v "$ROOT:/work" -w /work geek-eda:0.2 \
        verilator --lint-only -Wall -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL --top-module sync_dut "$rtl"
    lint_rc=$?
    check_rc LINT "$variant" "$lint_rc" "$expected_lint"

    run_logged "results/$variant.structure.log" python3 structural_check.py "$variant" "$rtl"
    structure_rc=$?
    check_rc STRUCTURE "$variant" "$structure_rc" "$expected_structure"
    check_marker "results/$variant.structure.log" "$structure_marker"

    run_logged "results/$variant.compile.log" iverilog -g2012 -Wall "${model_args[@]}" -s tb_sync \
        -o "build/$variant.vvp" "$rtl" tb_sync.sv
    compile_rc=$?
    check_rc COMPILE "$variant" "$compile_rc" 0

    sim_rc=125
    if [ "$compile_rc" -eq 0 ]; then
        run_logged "results/$variant.sim.log" vvp "build/$variant.vvp" "+VCD=results/$variant.vcd"
        sim_rc=$?
        check_marker "results/$variant.sim.log" "$sim_marker"
    fi
    check_expected_log "$variant"
    check_rc SIMULATION "$variant" "$sim_rc" "$expected_sim"
    printf '%s,%d,%d,%d\n' "$variant" "$lint_rc" "$structure_rc" "$sim_rc" >> results/summary.csv
done

printf '\nREGRESSION_ERRORS=%d\n' "$regression_errors"
if [ "$regression_errors" -ne 0 ]; then
    printf 'REGRESSION_FAIL: an observed result differed from its declared expectation\n'
    exit 1
fi
printf 'REGRESSION_PASS: correct/buffer/enable/repaired matched models; xor fault was rejected\n'
