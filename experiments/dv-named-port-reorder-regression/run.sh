#!/usr/bin/env bash
set -u

ROOT=$(cd "$(dirname "$0")" && pwd)
export RUN_ID="$(date +%Y%m%d%H%M%S)-$$"
mkdir -p "$ROOT/results" "$ROOT/build"
rm -f "$ROOT"/results/*_sim.log "$ROOT"/results/*_lint.log "$ROOT"/results/*_compile.log
rm -rf "$ROOT/build"
mkdir -p "$ROOT/build" "$ROOT/results/negative"

printf 'RUN_ID %s\n' "$RUN_ID"
iverilog -V 2>&1 | while IFS= read -r line; do
    printf 'VERSION %s\n' "$line"
    break
done
verilator --version | while IFS= read -r line; do printf 'VERSION %s\n' "$line"; done
node --version | while IFS= read -r line; do printf 'VERSION node %s\n' "$line"; done

expect_zero() {
    local name=$1
    shift
    bash "$ROOT/run-case.sh" "$name" "$@"
    local rc=$?
    if [[ "$rc" -ne 0 ]]; then
        printf 'RUN_FAIL expected_zero case=%s rc=%d\n' "$name" "$rc"
        exit 1
    fi
}

expect_fault() {
    local name=$1
    shift
    bash "$ROOT/run-case.sh" "$name" "$@"
    local rc=$?
    if [[ "$rc" -eq 1 ]]; then
        printf 'EXPECTED_NONZERO case=%s rc=1\n' "$name"
    else
        printf 'RUN_FAIL expected_fault case=%s rc=%d\n' "$name" "$rc"
        exit 1
    fi
}

expect_zero baseline_named named normal pass
expect_zero baseline_positional positional normal pass
expect_zero swap_named named normal pass -DPORT_SWAP_ENABLE_VALID
expect_fault swap_positional positional functional_fault pass -DPORT_SWAP_ENABLE_VALID
expect_zero recovered_swap_positional positional normal pass
node "$ROOT/compare-obs.mjs" "$ROOT/results/baseline_positional_sim.log" "$ROOT/results/recovered_swap_positional_sim.log" || exit 1
printf 'MUTATION_REPLAY mutation=swap_enable_valid fault=swap_positional fault_rc=1 recovery=recovered_swap_positional recovery_rc=0\n'

expect_fault missing_named named functional_fault fail -DOMIT_VALID
expect_zero recovered_missing_named named normal pass
node "$ROOT/compare-obs.mjs" "$ROOT/results/baseline_named_sim.log" "$ROOT/results/recovered_missing_named_sim.log" || exit 1
printf 'MUTATION_REPLAY mutation=delete_named_valid fault=missing_named fault_rc=1 recovery=recovered_missing_named recovery_rc=0\n'

expect_fault missing_positional positional functional_fault fail -DOMIT_VALID
expect_zero recovered_missing_positional positional normal pass
expect_fault add_named_legacy named functional_fault fail -DPORT_ADD_READY
expect_zero add_named_fixed named normal pass -DPORT_ADD_READY -DADD_READY_EXPLICIT
expect_fault add_positional_legacy positional functional_fault fail -DPORT_ADD_READY
expect_zero add_positional_fixed positional normal pass -DPORT_ADD_READY -DADD_READY_EXPLICIT
expect_fault param_named named functional_fault pass -DPARAM_GAIN_3
expect_fault param_positional positional functional_fault pass -DPARAM_GAIN_3

NEG="$ROOT/results/negative"
: > "$NEG/empty.log"
node "$ROOT/verify.mjs" "$NEG/empty.log" baseline_named "empty-run" >/dev/null 2>&1
rc=$?
if [[ "$rc" -eq 0 ]]; then printf 'RUN_FAIL negative=empty_log accepted\n'; exit 1; fi
printf 'NEGATIVE_REJECT name=empty_log rc=%d\n' "$rc"

printf 'RUN case=baseline_named run_id=%s-baseline_named\nSELF_REPORT pass=16\n' "$RUN_ID" > "$NEG/self_report_only.log"
node "$ROOT/verify.mjs" "$NEG/self_report_only.log" baseline_named "$RUN_ID-baseline_named" >/dev/null 2>&1
rc=$?
if [[ "$rc" -eq 0 ]]; then printf 'RUN_FAIL negative=self_report_only accepted\n'; exit 1; fi
printf 'NEGATIVE_REJECT name=self_report_only rc=%d\n' "$rc"

cp "$ROOT/results/baseline_named_sim.log" "$NEG/wrong_pass_count.log"
printf 'SELF_REPORT pass=999\n' >> "$NEG/wrong_pass_count.log"
node "$ROOT/verify.mjs" "$NEG/wrong_pass_count.log" baseline_named "$RUN_ID-baseline_named" >/dev/null 2>&1
rc=$?
if [[ "$rc" -eq 0 ]]; then printf 'RUN_FAIL negative=wrong_pass_count accepted\n'; exit 1; fi
printf 'NEGATIVE_REJECT name=wrong_pass_count rc=%d\n' "$rc"

node "$ROOT/verify.mjs" "$ROOT/results/baseline_named_sim.log" baseline_named "STALE-RUN-ID" >/dev/null 2>&1
rc=$?
if [[ "$rc" -eq 0 ]]; then printf 'RUN_FAIL negative=stale_run_id accepted\n'; exit 1; fi
printf 'NEGATIVE_REJECT name=stale_run_id rc=%d\n' "$rc"

awk '!/^OBS index=7 /' "$ROOT/results/baseline_named_sim.log" > "$NEG/missing_observation.log"
node "$ROOT/verify.mjs" "$NEG/missing_observation.log" baseline_named "$RUN_ID-baseline_named" >/dev/null 2>&1
rc=$?
if [[ "$rc" -eq 0 ]]; then printf 'RUN_FAIL negative=missing_observation accepted\n'; exit 1; fi
printf 'NEGATIVE_REJECT name=missing_observation rc=%d\n' "$rc"

printf 'RUN_PASS normal=8 functional_faults=7 compile_faults=0 mutations_replayed=2 recovery_rc=0 negative_rejects=5\n'
