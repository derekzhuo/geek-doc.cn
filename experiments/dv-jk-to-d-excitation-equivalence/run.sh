#!/usr/bin/env bash
set -u -o pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT" || exit 2
mkdir -p build results

printf '%s\n' 'bash run.sh'
version_text="$(iverilog -V 2>&1)"
printf 'TOOL %s\n' "${version_text%%$'\n'*}"

compile_one() {
    local name="$1"
    shift
    printf 'COMPILE %s\n' "$name"
    iverilog -g2012 -Wall "$@" -s tb_jk_to_d \
        -o "build/${name}.vvp" flip_flops.sv tb_jk_to_d.sv || exit 2
}

run_one() {
    local name="$1"
    local upper="$2"
    printf 'RUN %s\n' "$name"
    vvp "build/${name}.vvp" "+csv=results/${name}.csv" \
        > "results/${name}.log" 2>&1
    local rc=$?
    while IFS= read -r line; do printf '%s\n' "$line"; done < "results/${name}.log"
    printf '%s_EXIT=%d\n' "$upper" "$rc"
    printf -v "${name}_rc" '%d' "$rc"
}

require_line() {
    local file="$1"
    local expected="$2"
    if ! grep -Fqx "$expected" "$file"; then
        printf 'REGRESSION_FAIL %s missing: %s\n' "$file" "$expected"
        return 1
    fi
}

check_csv() {
    local file="$1"
    local mode="$2"
    local -a expected
    if [[ "$mode" == fault ]]; then
        expected=(
            '0,0,0,0,0,0,0,0,0,PASS'
            '0,0,0,1,0,0,0,0,0,PASS'
            '0,1,1,0,1,1,1,1,1,PASS'
            '0,1,1,1,1,1,1,1,1,PASS'
            '1,0,0,1,0,0,0,0,1,FAIL'
            '1,0,1,1,0,0,0,0,1,FAIL'
            '1,1,0,0,1,1,1,1,0,FAIL'
            '1,1,1,0,1,1,1,1,0,FAIL'
        )
    else
        expected=(
            '0,0,0,0,0,0,0,1,0,PASS'
            '0,0,0,1,0,0,0,1,0,PASS'
            '0,1,1,0,1,1,1,0,1,PASS'
            '0,1,1,1,1,1,1,0,1,PASS'
            '1,0,0,1,0,0,0,1,0,PASS'
            '1,0,1,1,0,0,0,1,0,PASS'
            '1,1,0,0,1,1,1,0,1,PASS'
            '1,1,1,0,1,1,1,0,1,PASS'
        )
    fi
    local row
    for row in "${expected[@]}"; do
        if ! grep -Fqx "$row" "$file"; then
            printf 'REGRESSION_FAIL %s missing or mismatched row: %s\n' "$file" "$row"
            return 1
        fi
    done
    local count
    count="$(grep -c '^[01],[01],[01],[01],' "$file")"
    if [[ "$count" -ne 8 ]]; then
        printf 'REGRESSION_FAIL %s expected 8 legal rows, got %s\n' "$file" "$count"
        return 1
    fi
}

compile_one normal
compile_one fault -DFAULT_K_NOT_INVERTED
compile_one rerun

run_one normal NORMAL
run_one fault FAULT
run_one rerun RERUN

printf 'EXIT_CODES normal=%d fault=%d rerun=%d\n' \
       "$normal_rc" "$fault_rc" "$rerun_rc"
printf '%s\n' "normal=$normal_rc fault=$fault_rc rerun=$rerun_rc" > results/exit_codes.txt

checks_ok=1
require_line results/normal.log 'SUMMARY total_checks=40 truth_checks=8 jk_clock_checks=16 legal_vectors=8 illegal_vectors=8 d_checks=8 conversion_checks=8 failures=0 conversion_mismatches=0' || checks_ok=0
require_line results/normal.log 'TEST_PASS all 40 checks passed; every legal JK vector matches D' || checks_ok=0
require_line results/fault.log 'SUMMARY total_checks=40 truth_checks=8 jk_clock_checks=16 legal_vectors=8 illegal_vectors=8 d_checks=8 conversion_checks=8 failures=4 conversion_mismatches=4' || checks_ok=0
require_line results/fault.log 'FIRST_FAILURE Q=1 D=0 conversion_mismatches=4' || checks_ok=0
require_line results/rerun.log 'SUMMARY total_checks=40 truth_checks=8 jk_clock_checks=16 legal_vectors=8 illegal_vectors=8 d_checks=8 conversion_checks=8 failures=0 conversion_mismatches=0' || checks_ok=0
require_line results/rerun.log 'TEST_PASS all 40 checks passed; every legal JK vector matches D' || checks_ok=0
check_csv results/normal.csv normal || checks_ok=0
check_csv results/fault.csv fault || checks_ok=0
check_csv results/rerun.csv normal || checks_ok=0

if [[ "$normal_rc" -eq 0 && "$fault_rc" -eq 1 && "$rerun_rc" -eq 0 && "$checks_ok" -eq 1 ]] && \
   cmp -s results/normal.csv results/rerun.csv; then
    printf '%s\n' 'REGRESSION_PASS 40 checks, 8 legal vectors, fault localized, corrected rerun identical'
    exit 0
fi

printf '%s\n' 'REGRESSION_FAIL exit codes, exact vectors, counts, fault location, or rerun mismatch'
exit 1
