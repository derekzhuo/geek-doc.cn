#!/usr/bin/env bash
set -u -o pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

sanitize_output() {
    local line
    while IFS= read -r line; do
        line="${line//"$ROOT"/\$ROOT}"
        printf '%s\n' "$line"
    done
}

main() {
BUILD="$ROOT/.build"
mkdir -p "$BUILD" "$ROOT/results"
failures=0
checks=0

version_output="$(iverilog -V 2>&1)"
printf 'TOOL %s\n' "${version_output%%$'\n'*}"
printf 'ROOT_LAYOUT rtl=11 include_a=22 include_b=33 common_CFG_WIDTH=8\n'

print_command() {
    local label="$1"
    local expected="$2"
    local source="$3"
    shift 3
    printf 'COMMAND case=%s iverilog -g2012 -DEXPECTED_HEADER_ID=%s' "$label" "$expected"
    printf ' %s' "$@"
    printf ' -s tb_include -o .build/%s.vvp %s\n' "$label" "$source"
}

run_success() {
    local label="$1"
    local cwd="$2"
    local source="$3"
    local expected="$4"
    shift 4
    local output="$BUILD/$label.vvp"
    local rc
    checks=$((checks + 1))
    printf '\n=== %s ===\n' "$label"
    printf 'CWD %s\n' "$cwd"
    print_command "$label" "$expected" "$source" "$@"
    (cd "$cwd" && iverilog -g2012 "-DEXPECTED_HEADER_ID=$expected" "$@" \
        -s tb_include -o "$output" "$source") 2>&1
    rc=$?
    printf 'COMPILE_EXIT case=%s rc=%d expected=0\n' "$label" "$rc"
    if [ "$rc" -ne 0 ]; then
        failures=$((failures + 1))
        return
    fi
    (cd "$cwd" && vvp "$output") 2>&1
    rc=$?
    printf 'RUN_EXIT case=%s rc=%d expected=0\n' "$label" "$rc"
    if [ "$rc" -ne 0 ]; then
        failures=$((failures + 1))
    fi
}

run_missing() {
    local label="$1"
    local cwd="$2"
    local source="$3"
    shift 3
    local output="$BUILD/$label.vvp"
    local rc
    checks=$((checks + 1))
    rm -f "$output"
    printf '\n=== %s ===\n' "$label"
    printf 'CWD %s\n' "$cwd"
    print_command "$label" 0 "$source" "$@"
    (cd "$cwd" && iverilog -g2012 -DEXPECTED_HEADER_ID=0 "$@" \
        -s tb_include -o "$output" "$source") 2>&1
    rc=$?
    printf 'COMPILE_EXIT case=%s rc=%d expected=1\n' "$label" "$rc"
    if [ "$rc" -ne 1 ] || [ -e "$output" ]; then
        printf 'FAIL case=%s expected_no_output=yes output_exists=%s\n' \
            "$label" "$([ -e "$output" ] && printf yes || printf no)"
        failures=$((failures + 1))
    else
        printf 'PASS case=%s missing_header_rejected output_exists=no\n' "$label"
    fi
}

run_fixed_from_caller() {
    local label="$1"
    local caller="$2"
    local output="$BUILD/fixed.vvp"
    local rc
    checks=$((checks + 1))
    printf '\n=== %s ===\n' "$label"
    printf 'CALLER %s\n' "$caller"
    printf 'BUILD_CWD %s\n' "$ROOT"
    printf 'COMMAND canonical-entry: cd ROOT && iverilog -g2012 -DEXPECTED_HEADER_ID=33 -IROOT/include_b -IROOT/include_a -s tb_include -o .build/fixed.vvp ROOT/rtl/tb_include.sv\n'
    (cd "$caller" && cd "$ROOT" && \
        iverilog -g2012 -DEXPECTED_HEADER_ID=33 \
        -I"$ROOT/include_b" -I"$ROOT/include_a" \
        -s tb_include -o "$output" "$ROOT/rtl/tb_include.sv") 2>&1
    rc=$?
    printf 'COMPILE_EXIT case=%s rc=%d expected=0\n' "$label" "$rc"
    if [ "$rc" -ne 0 ]; then
        failures=$((failures + 1))
        return
    fi
    cp "$output" "$BUILD/$label.vvp"
    (cd "$ROOT" && iverilog -g2012 -E -DEXPECTED_HEADER_ID=33 \
        -I"$ROOT/include_b" -I"$ROOT/include_a" \
        -o "$BUILD/fixed.preprocessed.sv" "$ROOT/rtl/tb_include.sv") 2>&1
    rc=$?
    printf 'PREPROCESS_EXIT case=%s rc=%d expected=0\n' "$label" "$rc"
    if [ "$rc" -ne 0 ]; then
        failures=$((failures + 1))
        return
    fi
    cp "$BUILD/fixed.preprocessed.sv" "$BUILD/$label.preprocessed.sv"
    (cd "$caller" && vvp "$output") 2>&1
    rc=$?
    printf 'RUN_EXIT case=%s rc=%d expected=0\n' "$label" "$rc"
    if [ "$rc" -ne 0 ]; then
        failures=$((failures + 1))
    fi
}

run_missing root-no-I "$ROOT" rtl/tb_include.sv
run_success src-no-I "$ROOT/rtl" tb_include.sv 11
run_success include-a-no-I "$ROOT/include_a" ../rtl/tb_include.sv 22
run_success root-rtl-first "$ROOT" rtl/tb_include.sv 11 -Irtl -Iinclude_a -Iinclude_b
run_success root-a-first "$ROOT" rtl/tb_include.sv 22 -Iinclude_a -Irtl -Iinclude_b
run_success root-b-first "$ROOT" rtl/tb_include.sv 33 -Iinclude_b -Iinclude_a -Irtl
run_success src-with-a-b "$ROOT/rtl" tb_include.sv 11 -I../include_a -I../include_b
run_missing root-missing-only "$ROOT" rtl/tb_include.sv -Idoes-not-exist
run_success root-missing-then-a "$ROOT" rtl/tb_include.sv 22 -Idoes-not-exist -Iinclude_a

run_fixed_from_caller fixed-from-root "$ROOT"
run_fixed_from_caller fixed-from-tmp /tmp
run_fixed_from_caller fixed-from-rtl "$ROOT/rtl"

printf '\n=== deterministic-preprocessor-comparison ===\n'
if cmp -s "$BUILD/fixed-from-root.preprocessed.sv" "$BUILD/fixed-from-tmp.preprocessed.sv" && \
   cmp -s "$BUILD/fixed-from-root.preprocessed.sv" "$BUILD/fixed-from-rtl.preprocessed.sv"; then
    printf 'PASS deterministic_preprocessed_identical=yes callers=root,tmp,rtl\n'
else
    printf 'FAIL deterministic_preprocessed_identical=no\n'
    failures=$((failures + 1))
fi
if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$BUILD/fixed-from-root.preprocessed.sv" "$BUILD/fixed-from-tmp.preprocessed.sv" "$BUILD/fixed-from-rtl.preprocessed.sv"
else
    sha256sum "$BUILD/fixed-from-root.preprocessed.sv" "$BUILD/fixed-from-tmp.preprocessed.sv" "$BUILD/fixed-from-rtl.preprocessed.sv"
fi
checks=$((checks + 1))
printf '\nSUMMARY checks=%d failures=%d\n' "$checks" "$failures"
if [ "$failures" -eq 0 ]; then
    printf 'ALL_EXPECTATIONS_PASSED\n'
    exit 0
fi
printf 'UNEXPECTED_RESULTS\n'
exit 1
}

main 2>&1 | sanitize_output
exit "${PIPESTATUS[0]}"
