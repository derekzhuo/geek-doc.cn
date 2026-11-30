#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$ROOT/build"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$BUILD"

iverilog -g2012 -Wall -s tb_case_matrix \
    -o "$BUILD/tb_case_matrix.vvp" \
    "$ROOT/case_selectors.sv" "$ROOT/tb_case_matrix.sv"

expect_reject() {
    local name="$1"
    local fixture="$2"
    local reason="$3"
    local log="$TMP/$name.log"
    local rc

    set +e
    vvp "$BUILD/tb_case_matrix.vvp" "+EXPECTED=$fixture" >"$log" 2>&1
    rc=$?
    set -e
    if [[ $rc -eq 0 ]]; then
        printf 'FAIL: %s unexpectedly passed\n' "$name" >&2
        return 1
    fi
    if ! grep -F "$reason" "$log" >/dev/null; then
        printf 'FAIL: %s did not report %s\n' "$name" "$reason" >&2
        return 1
    fi
    printf 'PASS: %s rejected with exit=%d\n' "$name" "$rc"
}

{
    printf '%s\n' 'selector,exact,casez_selector,casex_selector,casez_item,casex_item'
    printf '%s\n' '0,0,0,0,3,3' '1,1,1,1,3,3' 'x,2,2,0,3,3' 'x,2,2,0,3,3'
} >"$TMP/duplicate.csv"
expect_reject duplicate "$TMP/duplicate.csv" 'duplicate selector'

{
    printf '%s\n' 'wrong,exact,casez_selector,casex_selector,casez_item,casex_item'
    printf '%s\n' '0,0,0,0,3,3' '1,1,1,1,3,3' 'x,2,2,0,3,3' 'z,3,0,0,3,3'
} >"$TMP/header.csv"
expect_reject header "$TMP/header.csv" 'invalid expected table header'
