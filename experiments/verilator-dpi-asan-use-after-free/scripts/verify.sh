#!/usr/bin/env bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT" || exit 1
mkdir -p results run

pass_count=0
fail_count=0

pass() {
    pass_count=$((pass_count + 1))
    printf 'PASS %s\n' "$1"
}

fail() {
    fail_count=$((fail_count + 1))
    printf 'FAIL %s\n' "$1"
}

assert_eq() {
    local actual=$1 expected=$2 label=$3
    if [[ "$actual" == "$expected" ]]; then
        pass "$label: $actual"
    else
        fail "$label: expected [$expected], got [$actual]"
    fi
}

assert_contains() {
    local file=$1 pattern=$2 label=$3
    if grep -Eq "$pattern" "$file"; then
        pass "$label"
    else
        fail "$label (missing pattern: $pattern)"
    fi
}

assert_not_contains() {
    local file=$1 pattern=$2 label=$3
    if grep -Eq "$pattern" "$file"; then
        fail "$label (unexpected pattern: $pattern)"
    else
        pass "$label"
    fi
}

extract_section() {
    local input=$1 start=$2 end=$3 output=$4
    awk -v start="$start" -v end="$end" '
        index($0, start) { copying=1 }
        end != "" && index($0, end) { copying=0 }
        copying { print }
    ' "$input" > "$output"
}

printf '$ bash scripts/verify.sh\n'
printf '\n=== ENVIRONMENT ===\n'
{
    grep '^PRETTY_NAME=' /etc/os-release
    printf 'architecture='; uname -m
    verilator --version
    g++ --version | head -n 1
    make --version | head -n 1
    printf 'ASAN_OPTIONS=detect_leaks=0:abort_on_error=0:exitcode=86\n'
} | tee results/environment.txt

ASAN_OPTIONS_VALUE='detect_leaks=0:abort_on_error=0:exitcode=86'
export ASAN_OPTIONS="$ASAN_OPTIONS_VALUE"

printf '\n=== BUGGY: OWNER RELEASED BEFORE LATE CALLBACK ===\n'
buggy_log=results/buggy-asan.log
{
    printf '$ ASAN_OPTIONS=%s ../build/buggy/Vtop\n' "$ASAN_OPTIONS_VALUE"
} > "$buggy_log"
(
    cd run || exit 1
    ASAN_OPTIONS="$ASAN_OPTIONS_VALUE" ../build/buggy/Vtop
) >> "$buggy_log" 2>&1
buggy_rc=$?
printf '[exit_code] %d\n' "$buggy_rc" >> "$buggy_log"
cat "$buggy_log"
printf '%s\n' "$buggy_rc" > results/buggy-asan.rc
assert_eq "$buggy_rc" "86" "ASan buggy exit code is explicitly fixed to 86"
assert_contains "$buggy_log" 'ERROR: AddressSanitizer: heap-use-after-free' \
    "ASan diagnoses heap-use-after-free"
assert_contains "$buggy_log" 'READ of size 4' "invalid access is a four-byte READ"
assert_contains "$buggy_log" 'DPI_ALLOC ptr=0x[0-9a-f]+ tx_id=41 payload=112' \
    "allocation and vector parameters are present"
assert_contains "$buggy_log" 'DPI_RELEASE_END owner=(0x0|\(nil\)) callback_alias=0x[0-9a-f]+' \
    "owner is cleared while callback alias remains"
assert_contains "$buggy_log" 'SV_AFTER_RELEASE' "SV reaches the explicit release"
assert_not_contains "$buggy_log" 'SV_AFTER_LATE_CALLBACK' \
    "ASan stops before SV resumes after the invalid callback"
assert_contains "$buggy_log" 'SUMMARY: AddressSanitizer: heap-use-after-free.*callback_dispatch' \
    "summary names callback_dispatch"

extract_section "$buggy_log" 'ERROR: AddressSanitizer' 'freed by thread T0 here:' \
    results/buggy-access-stack.txt
extract_section "$buggy_log" 'freed by thread T0 here:' 'previously allocated by thread T0 here:' \
    results/buggy-freed-stack.txt
extract_section "$buggy_log" 'previously allocated by thread T0 here:' '' \
    results/buggy-allocated-stack.txt
assert_contains results/buggy-access-stack.txt '#[0-9]+ .*callback_dispatch.*dpi_buggy\.cpp' \
    "access stack names callback_dispatch and its source file"
assert_contains results/buggy-access-stack.txt '#[0-9]+ .*Vdpiimwrap' \
    "access stack retains the generated DPI wrapper"
assert_contains results/buggy-freed-stack.txt 'operator delete' \
    "freed stack contains operator delete"
assert_contains results/buggy-freed-stack.txt '#[0-9]+ .*transaction_release.*dpi_buggy\.cpp' \
    "freed stack names transaction_release"
assert_contains results/buggy-allocated-stack.txt 'operator new' \
    "allocation stack contains operator new"
assert_contains results/buggy-allocated-stack.txt '#[0-9]+ .*transaction_create.*dpi_buggy\.cpp' \
    "allocation stack names transaction_create"

printf '\n=== FIXED: CALLBACK OWNS A SHARED REFERENCE ===\n'
fixed_log=results/fixed-asan.log
{
    printf '$ ASAN_OPTIONS=%s ../build/fixed/Vtop\n' "$ASAN_OPTIONS_VALUE"
} > "$fixed_log"
(
    cd run || exit 1
    ASAN_OPTIONS="$ASAN_OPTIONS_VALUE" ../build/fixed/Vtop
) >> "$fixed_log" 2>&1
fixed_rc=$?
printf '[exit_code] %d\n' "$fixed_rc" >> "$fixed_log"
cat "$fixed_log"
printf '%s\n' "$fixed_rc" > results/fixed-asan.rc
assert_eq "$fixed_rc" "0" "fixed ASan run exits zero"
assert_not_contains "$fixed_log" 'ERROR: AddressSanitizer' "fixed run has no ASan error"
assert_contains "$fixed_log" 'DPI_RELEASE_END owner=(0x0|\(nil\)) callback=0x[0-9a-f]+ refs=1' \
    "owner release leaves one callback reference"
assert_contains "$fixed_log" 'CALLBACK_READ cycle=7 tx_id=41 payload=112' \
    "early callback reads the same vector values"
assert_contains "$fixed_log" 'CALLBACK_READ cycle=9 tx_id=41 payload=112' \
    "late callback reads the same vector values after owner release"
assert_contains "$fixed_log" 'SV_AFTER_LATE_CALLBACK' \
    "SV resumes after the late callback"
assert_contains "$fixed_log" 'FIXED_VECTOR_PASS dispatches=2 failures=0' \
    "fixed vector validates two callbacks and zero checksum failures"
assert_contains "$fixed_log" 'TB_VECTOR_RETURNED' "C++ testbench returns normally"

printf '\n=== UNINSTRUMENTED BUGGY CONTROL (UB, NO CRASH PROMISE) ===\n'
plain_log=results/plain-uninstrumented.log
{
    printf '$ ../build/plain/Vtop\n'
} > "$plain_log"
(
    cd run || exit 1
    ../build/plain/Vtop
) >> "$plain_log" 2>&1
plain_rc=$?
printf '[exit_code] %d\n' "$plain_rc" >> "$plain_log"
cat "$plain_log"
printf '%s\n' "$plain_rc" > results/plain-uninstrumented.rc
assert_contains "$plain_log" 'SV_VECTOR_BEGIN token=41 payload=112' \
    "plain control uses the same SV vector"
assert_not_contains "$plain_log" 'AddressSanitizer' "plain control has no ASan runtime report"
if [[ "$plain_rc" == "0" ]] && \
   grep -Eq 'CALLBACK_READ cycle=9 tx_id=41 payload=112' "$plain_log"; then
    printf 'NOTE plain_observed=surface_normal rc=0 stale fields still contained expected values; this is not guaranteed\n'
elif [[ "$plain_rc" == "2" ]] && grep -Eq 'TB_VECTOR_FAIL' "$plain_log"; then
    printf 'NOTE plain_observed=validation_failed_without_asan rc=2; the test rejected changed data, not a crash\n'
elif [[ "$plain_rc" == "0" ]]; then
    printf 'NOTE plain_observed=completed_with_other_values rc=0; no crash does not prove validity\n'
else
    printf 'NOTE plain_observed=other_exit rc=%d; absence of an ASan diagnosis remains the important distinction\n' "$plain_rc"
fi

printf '\n=== VECTOR AND RESULT SUMMARY ===\n'
assert_eq "$(grep -c 'SV_VECTOR_BEGIN token=41 payload=112' "$buggy_log")" "1" \
    "buggy log contains one fixed vector header"
assert_eq "$(grep -c 'SV_VECTOR_BEGIN token=41 payload=112' "$fixed_log")" "1" \
    "fixed log contains one fixed vector header"
assert_eq "$(grep -c 'CALLBACK_READ cycle=7' "$buggy_log")" "1" \
    "buggy run completed the early valid callback"
assert_eq "$(grep -c 'CALLBACK_READ cycle=7' "$fixed_log")" "1" \
    "fixed run completed the early valid callback"

printf '\nSUMMARY assertions_pass=%d assertions_fail=%d buggy_rc=%d fixed_rc=%d plain_rc=%d\n' \
    "$pass_count" "$fail_count" "$buggy_rc" "$fixed_rc" "$plain_rc"
if [[ "$fail_count" -ne 0 ]]; then
    printf 'VERIFY FAIL\n'
    exit 1
fi
printf 'VERIFY ALL-OK\n'
