#!/usr/bin/env bash
set -u -o pipefail

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
cd "$ROOT" || exit 2
rm -rf build results
mkdir -p build results

fail() {
    printf 'HARNESS_FAIL %s\n' "$1"
    exit 1
}

run_phase() {
    local phase="$1"
    local expected_vvp_rc="$2"
    local policy="$3"
    local rc

    printf '$ vvp build/%s.vvp +CSV=results/%s.csv +SUMMARY=results/%s.summary\n' \
        "$phase" "$phase" "$phase"
    vvp "build/$phase.vvp" "+CSV=results/$phase.csv" \
        "+SUMMARY=results/$phase.summary" >"results/$phase.log" 2>&1
    rc=$?
    printf 'VVP_EXIT phase=%s actual=%d expected=%d\n' "$phase" "$rc" "$expected_vvp_rc"
    [ "$rc" -eq "$expected_vvp_rc" ] || fail "$phase vvp exit code"
    cat "results/$phase.log"

    printf '$ node check.mjs results/%s.csv results/%s.summary %s\n' \
        "$phase" "$phase" "$policy"
    node check.mjs "results/$phase.csv" "results/$phase.summary" "$policy" \
        >"results/$phase.check.log" 2>&1
    rc=$?
    cat "results/$phase.check.log"
    printf 'CHECK_EXIT phase=%s actual=%d expected=0\n' "$phase" "$rc"
    [ "$rc" -eq 0 ] || fail "$phase independent checker"

    cmp "results/$phase.log" "expected/$phase.log" || fail "$phase log differs"
    cmp "results/$phase.check.log" "expected/$phase.check.log" || fail "$phase checker log differs"
    cmp "results/$phase.csv" "expected/$phase.csv" || fail "$phase CSV differs"
    cmp "results/$phase.summary" "expected/$phase.summary" || fail "$phase summary differs"
    printf 'CMP_PASS phase=%s artifacts=log,check,csv,summary\n' "$phase"
}

printf '$ iverilog -g2012 -s tb_fsm_illegal_matrix -o build/normal.vvp fsm_illegal_spec.sv tb_fsm_illegal_matrix.sv\n'
iverilog -g2012 -s tb_fsm_illegal_matrix -o build/normal.vvp \
    fsm_illegal_spec.sv tb_fsm_illegal_matrix.sv || fail 'normal compile'
run_phase normal 0 --expect-pass

printf '$ iverilog -g2012 -DBUG_NO_DEFAULT_RECOVERY -s tb_fsm_illegal_matrix -o build/faulty.vvp fsm_illegal_spec.sv tb_fsm_illegal_matrix.sv\n'
iverilog -g2012 -DBUG_NO_DEFAULT_RECOVERY -s tb_fsm_illegal_matrix -o build/faulty.vvp \
    fsm_illegal_spec.sv tb_fsm_illegal_matrix.sv || fail 'faulty compile'
run_phase faulty 1 --expect-fault

printf '$ iverilog -g2012 -s tb_fsm_illegal_matrix -o build/recovery.vvp fsm_illegal_spec.sv tb_fsm_illegal_matrix.sv\n'
iverilog -g2012 -s tb_fsm_illegal_matrix -o build/recovery.vvp \
    fsm_illegal_spec.sv tb_fsm_illegal_matrix.sv || fail 'recovery compile'
run_phase recovery 0 --expect-pass

cmp results/normal.log results/recovery.log || fail 'recovery log is not identical'
cmp results/normal.csv results/recovery.csv || fail 'recovery CSV is not identical'
cmp results/normal.summary results/recovery.summary || fail 'recovery summary is not identical'
cmp results/normal.check.log results/recovery.check.log || fail 'recovery checker log is not identical'
printf 'RECOVERY_IDENTICAL artifacts=log,check,csv,summary\n'
printf 'REGRESSION_PASS normal_vvp=0 faulty_vvp=1 recovery_vvp=0 scenarios=24 checks=105 fault_rows=3\n'
