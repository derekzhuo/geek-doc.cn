#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")"
CXX="${CXX:-clang++}"
FLAGS=(-std=c++17 -Wall -Wextra -Werror -Iinclude)
mkdir -p .build results
failures=0

printf '# command: bash run.sh\n'
printf 'compiler: '
"$CXX" --version | { IFS= read -r line; printf '%s\n' "$line"; }

expect_redefinition() {
    local name="$1"
    local source="$2"
    "$CXX" "${FLAGS[@]}" "$source" -o ".build/$name" >"results/$name.log" 2>&1
    local rc=$?
    printf '[%s] compile_rc=%d\n' "$name" "$rc"
    if [[ $rc -eq 0 ]]; then
        printf 'FAIL: %s unexpectedly compiled\n' "$name"
        failures=$((failures + 1))
        return
    fi
    if ! grep -q 'macro redefined' "results/$name.log"; then
        printf 'FAIL: %s lacks macro-redefinition diagnostic\n' "$name"
        failures=$((failures + 1))
        return
    fi
    grep -m1 'error:.*macro redefined' "results/$name.log"
}

expect_redefinition order-vendor-first src/order_vendor_first.cpp
expect_redefinition order-project-first src/order_project_first.cpp

if ! "$CXX" "${FLAGS[@]}" src/undef_boundary.cpp -o .build/undef_boundary >results/undef-build.log 2>&1; then
    printf 'FAIL: undef build\n'
    failures=$((failures + 1))
else
    undef_output="$(.build/undef_boundary)"
    undef_rc=$?
    printf '[undef] run_rc=%d %s\n' "$undef_rc" "$undef_output"
    printf '%s\n' "$undef_output" >results/undef-run.log
    if [[ $undef_rc -ne 0 || "$undef_output" != *'vendor_limit=16 project_limit=8'* ]]; then
        printf 'FAIL: undef semantic boundary mismatch\n'
        failures=$((failures + 1))
    fi
fi

if ! "$CXX" -std=c++17 -Iinclude -E -dD src/preprocess_view.cpp >results/preprocess_view.ii 2>results/preprocess-view.log; then
    printf 'FAIL: preprocessing probe\n'
    failures=$((failures + 1))
else
    grep -E '^#define EDA_MAX_CHANNELS|^#undef EDA_MAX_CHANNELS|vendor_before_undef|project_after_undef' results/preprocess_view.ii >results/preprocess-summary.log
    printf '[preprocess] preserved %s boundary lines\n' "$(wc -l <results/preprocess-summary.log | tr -d ' ')"
fi

if ! "$CXX" "${FLAGS[@]}" src/vendor_adapter.cpp src/pimpl_client.cpp -o .build/pimpl_client >results/pimpl-build.log 2>&1; then
    printf 'FAIL: PIMPL build\n'
    failures=$((failures + 1))
else
    pimpl_output="$(.build/pimpl_client)"
    pimpl_rc=$?
    printf '[pimpl] run_rc=%d %s\n' "$pimpl_rc" "$pimpl_output"
    printf '%s\n' "$pimpl_output" >results/pimpl-run.log
    if [[ $pimpl_rc -ne 0 || "$pimpl_output" != *'adapter_limit=16 project_limit=8 vendor_header_leaked=0'* ]]; then
        printf 'FAIL: PIMPL API boundary mismatch\n'
        failures=$((failures + 1))
    fi
fi

if [[ $failures -ne 0 ]]; then
    printf 'RESULT: FAIL failures=%d\n' "$failures"
    exit 1
fi
printf 'RESULT: PASS both orders rejected; undef values audited; PIMPL boundary isolated\n'
