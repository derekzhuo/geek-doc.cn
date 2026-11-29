#!/usr/bin/env bash
set -u
set -o pipefail

mkdir -p results
failures=0
yosys -V

run_case() {
    local name="$1"
    local expected_rc="$2"
    local commands="$3"
    local rc

    printf '\n===== CASE: %s =====\n' "$name"
    printf '$ yosys -Q -T -p "%s"\n' "$commands"
    yosys -Q -T -p "$commands" 2>&1 | tee "results/${name}.log"
    rc=${PIPESTATUS[0]}
    printf 'YOSYS_EXIT=%s EXPECTED_EXIT=%s\n' "$rc" "$expected_rc"
    if [ "$rc" -ne "$expected_rc" ]; then
        printf 'UNEXPECTED_EXIT case=%s\n' "$name"
        failures=$((failures + 1))
    fi
}

run_case missing-module 1 \
    'read_verilog rtl/counter.v; hierarchy -check -top counter; check; stat'
run_case implicit-single-top 0 \
    'read_verilog rtl/counter.v rtl/tick_enable.v; hierarchy -check; check; stat'
run_case implicit-multi-top 0 \
    'read_verilog rtl/counter.v rtl/tick_enable.v rtl/detached.v; hierarchy -check; check; stat'
run_case explicit-fixed-top 0 \
    'read_verilog rtl/counter.v rtl/tick_enable.v rtl/detached.v; hierarchy -check -top counter; check; stat'

grep -q "referenced in module .*counter.*u_tick.*is not part of the design" results/missing-module.log || failures=$((failures + 1))
if grep -q 'Top module:' results/implicit-single-top.log; then failures=$((failures + 1)); fi
if grep -q '=== design hierarchy ===' results/implicit-single-top.log; then failures=$((failures + 1)); fi
if grep -q 'Top module:' results/implicit-multi-top.log; then failures=$((failures + 1)); fi
if grep -q '=== design hierarchy ===' results/implicit-multi-top.log; then failures=$((failures + 1)); fi
grep -q '=== detached ===' results/implicit-multi-top.log || failures=$((failures + 1))
grep -q 'Found and reported 0 problems' results/implicit-multi-top.log || failures=$((failures + 1))
grep -q 'Top module:  \\counter' results/explicit-fixed-top.log || failures=$((failures + 1))
grep -q 'Removing unused module .*detached' results/explicit-fixed-top.log || failures=$((failures + 1))
grep -q 'Found and reported 0 problems' results/explicit-fixed-top.log || failures=$((failures + 1))
grep -q '=== design hierarchy ===' results/explicit-fixed-top.log || failures=$((failures + 1))

printf '\n===== REGRESSION SUMMARY =====\n'
printf 'missing-module: expected hierarchy error observed\n'
printf 'implicit-single-top: no explicit root, per-module statistics only\n'
printf 'implicit-multi-top: both roots retained, no ambiguity error\n'
printf 'explicit-fixed-top: counter retained, detached removed, check clean\n'
printf 'REGRESSION_FAILURES=%s\n' "$failures"

if [ "$failures" -ne 0 ]; then
    exit 1
fi
printf 'REGRESSION_PASS\n'
