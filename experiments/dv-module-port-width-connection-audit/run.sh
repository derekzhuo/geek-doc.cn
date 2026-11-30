#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

printf 'bash run.sh%s\n' "${1:+ $1}"
verilator --version

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

fail() {
    printf 'AUDIT_FAIL: %s\n' "$1"
    exit 1
}

run_case() {
    local name="$1"
    local expected_rc="$2"
    local expected="$3"
    local log="$TMP_DIR/$name.log"
    local rc actual_total expected_total=0

    printf '\n=== %s ===\n' "$name"
    printf '$ verilator --lint-only -Wall --top-module %s port_width_leaf.sv %s.sv\n' "$name" "$name"
    set +e
    verilator --lint-only -Wall --top-module "$name" \
        port_width_leaf.sv "$name.sv" >"$log" 2>&1
    rc=$?
    set -e
    [[ -s "$log" ]] || fail "$name produced an empty Verilator log"
    while IFS= read -r line; do printf '%s\n' "$line"; done <"$log"
    printf '%s exit=%s\n' "$name" "$rc"
    [[ "$rc" -eq "$expected_rc" ]] || fail "$name expected exit $expected_rc, got $rc"

    actual_total="$(grep -c '%Warning-' "$log" || true)"
    if [[ "$expected" != "-" ]]; then
        local spec code count line actual_count
        for spec in $expected; do
            IFS=: read -r code count line <<<"$spec"
            expected_total=$((expected_total + count))
            actual_count="$(grep -c "%Warning-$code:" "$log" || true)"
            [[ "$actual_count" -eq "$count" ]] || fail "$name expected $count $code, got $actual_count"
            grep -q "%Warning-$code: $name.sv:$line:" "$log" || \
                fail "$name missing $code at source line $line"
        done
    fi
    [[ "$actual_total" -eq "$expected_total" ]] || \
        fail "$name expected $expected_total total warnings, got $actual_total"

    if [[ "$expected_rc" -eq 0 ]]; then
        grep -q '^- V e r i l a t i o n .*R e p o r t: Verilator ' "$log" || \
            fail "$name successful exit lacked the Verilator completion report"
        if grep -q '%Error:' "$log"; then fail "$name unexpectedly contained %Error"; fi
        printf '%s audit: zero target diagnostics\n' "$name"
    else
        grep -q '%Error: Exiting due to' "$log" || fail "$name did not reach warning-fatal exit"
    fi
}

if [[ "${1:-}" == "--negative-control" ]]; then
    # Deliberately require the known-bad named/expand case to pass.
    # A working audit must reject this impossible expectation with exit 1.
    run_case named_expand_broken 0 "-"
    fail "negative control was not detected"
fi

run_case named_expand_broken      1 "WIDTHEXPAND:1:6"
run_case named_trunc_broken       1 "WIDTHTRUNC:1:8"
run_case positional_expand_broken 1 "WIDTHEXPAND:1:5"
run_case positional_trunc_broken  1 "WIDTHTRUNC:1:7"
run_case implicit_expand_broken   1 "IMPLICIT:1:5 WIDTHTRUNC:1:5 WIDTHEXPAND:1:7 UNUSEDSIGNAL:1:2"

run_case named_expand_fixed       0 "-"
run_case named_trunc_fixed        0 "-"
run_case positional_expand_fixed  0 "-"
run_case positional_trunc_fixed   0 "-"
run_case implicit_expand_fixed    0 "-"
run_case waived_trunc             0 "-"

printf '\nPASS: 5 broken cases failed with exact codes/lines; 5 fixed cases and 1 scoped waiver exited 0.\n'
printf 'PASS: positional and named connections both covered; implicit-net chain and zero-warning recovery verified.\n'
