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
    local expected_error="$3"
    local expected_previous="$4"
    "$CXX" "${FLAGS[@]}" "$source" -o ".build/$name" >"results/$name.log" 2>&1
    local rc=$?
    printf '[%s] compile_rc=%d\n' "$name" "$rc"
    if [[ $rc -ne 1 ]]; then
        printf 'FAIL: %s expected compile_rc=1, got %d\n' "$name" "$rc"
        failures=$((failures + 1))
        return
    fi
    if ! grep -Fqx "$expected_error" "results/$name.log" ||
        ! grep -Fqx "$expected_previous" "results/$name.log" ||
        [[ $(grep -c 'error:' "results/$name.log") -ne 1 ]]; then
        printf 'FAIL: %s has unexpected diagnostics\n' "$name"
        failures=$((failures + 1))
        return
    fi
    grep -Fm1 'error:' "results/$name.log"
}

expect_redefinition order-vendor-first src/order_vendor_first.cpp \
    "include/project/project_config.hpp:4:9: error: 'EDA_MAX_CHANNELS' macro redefined [-Werror,-Wmacro-redefined]" \
    'include/vendor/eda_vendor.hpp:5:9: note: previous definition is here'
expect_redefinition order-project-first src/order_project_first.cpp \
    "include/vendor/eda_vendor.hpp:5:9: error: 'EDA_MAX_CHANNELS' macro redefined [-Werror,-Wmacro-redefined]" \
    'include/project/project_config.hpp:4:9: note: previous definition is here'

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
    if ! diff -u <(printf '%s\n' \
        '#define EDA_MAX_CHANNELS 16' \
        'int vendor_before_undef = vendor::channel_limit();' \
        '#undef EDA_MAX_CHANNELS' \
        '#define EDA_MAX_CHANNELS 8' \
        'int project_after_undef = project::channel_limit();') \
        results/preprocess-summary.log; then
        printf 'FAIL: preprocessing boundary mismatch\n'
        failures=$((failures + 1))
    fi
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
