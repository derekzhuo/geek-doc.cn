#!/usr/bin/env bash
set -u

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
rm -rf build results
mkdir -p build results

RTL=(delay1.sv pulse_chain.sv)
STATUS=results/status.log
: > "$STATUS"

run_case() {
    local variant="$1"
    local n="$2"
    local defines="$3"
    local mode="$4"
    local sim="build/${variant}_N${n}.vvp"
    local compile_log="results/${variant}_N${n}_compile.log"
    local sim_log="results/${variant}_N${n}_sim.log"
    local rc

    echo "CASE variant=${variant} N=${n}"
    # shellcheck disable=SC2086
    iverilog -g2012 -Wall $defines -s tb_pulse_chain -Ptb_pulse_chain.N="$n" \
        -o "$sim" "${RTL[@]}" tb_pulse_chain.sv > "$compile_log" 2>&1
    rc=$?
    cat "$compile_log"
    echo "COMPILE_EXIT variant=${variant} N=${n} rc=${rc}" | tee -a "$STATUS"
    if [ "$rc" -ne 0 ]; then
        exit "$rc"
    fi

    vvp "$sim" > "$sim_log" 2>&1
    rc=$?
    cat "$sim_log"
    echo "SIM_EXIT variant=${variant} N=${n} rc=${rc}" | tee -a "$STATUS"

    if [ "$mode" = "mutant" ]; then
        if [ "$rc" -eq 0 ]; then
            echo "ASSERT_FAIL mutant simulation unexpectedly passed"
            exit 1
        fi
    elif [ "$rc" -ne 0 ]; then
        exit "$rc"
    fi

    node verify.mjs "$sim_log" "$n" "$mode" || exit $?
}

lint_case() {
    local variant="$1"
    local n="$2"
    local defines="$3"
    local lint_log="results/${variant}_N${n}_lint.log"
    local rc

    # shellcheck disable=SC2086
    verilator --lint-only -Wall $defines --top-module pulse_chain -GN="$n" \
        "${RTL[@]}" > "$lint_log" 2>&1
    rc=$?
    cat "$lint_log"
    echo "LINT_EXIT variant=${variant} N=${n} rc=${rc}" | tee -a "$STATUS"
    if [ "$rc" -ne 0 ]; then
        exit "$rc"
    fi
}

for n in 1 2 5; do
    run_case correct "$n" "" normal
    lint_case correct "$n" ""
done

expect_verify_reject() {
    local name="$1"
    local log="$2"
    local out="results/${name}_verify.log"
    local rc

    node verify.mjs "$log" 1 normal > "$out" 2>&1
    rc=$?
    cat "$out"
    echo "CHECKER_REJECT_EXIT name=${name} rc=${rc}" | tee -a "$STATUS"
    if [ "$rc" -eq 0 ]; then
        echo "ASSERT_FAIL checker accepted invalid evidence: ${name}"
        exit 1
    fi
}

: > results/checker_empty.log
printf 'TEST_COMPLETE N=1 errors=0\n' > results/checker_claim_only.log
node -e 'const fs=require("node:fs"); const text=fs.readFileSync("results/correct_N1_sim.log", "utf8").replace("TRACE cycle=0 cell=0 q=1", "TRACE cycle=0 cell=0 q=0"); fs.writeFileSync("results/checker_wrong_trace.log", text);'
expect_verify_reject empty results/checker_empty.log
expect_verify_reject claim_only results/checker_claim_only.log
expect_verify_reject wrong_trace results/checker_wrong_trace.log

run_case mutant 5 -DMUTATE_OFF_BY_ONE mutant
lint_case mutant 5 -DMUTATE_OFF_BY_ONE

run_case recovered 5 "" normal
cmp -s results/correct_N5_sim.log results/recovered_N5_sim.log
rc=$?
echo "RECOVERY_CMP_EXIT rc=${rc}" | tee -a "$STATUS"
if [ "$rc" -ne 0 ]; then
    echo "ASSERT_FAIL recovered trace differs from original correct N=5 trace"
    exit 1
fi

echo "RECOVERY_MATCH variant=recovered N=5 reference=correct_N5_sim.log"
echo "RUN_PASS normal_N=1,2,5 mutant_N=5_failed_as_expected recovery_N=5_identical"
