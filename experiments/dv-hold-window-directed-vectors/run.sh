#!/usr/bin/env bash
set -u -o pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT" || exit 2
mkdir -p build results

check_csv() {
    local file="$1"
    local mode="$2"
    local -a expected
    if [[ "$mode" == fault ]]; then
        expected=(
            '1,1,0,500,2000,VIOLATION,    CLEAR,0,1,1,FAIL'
            '2,0,1,1000,2000,VIOLATION,    CLEAR,0,0,0,FAIL'
            '3,1,0,1500,2000,VIOLATION,    CLEAR,0,1,1,FAIL'
            '4,0,1,2000,2000,    CLEAR,    CLEAR,0,0,0,PASS'
            '5,1,0,2500,2000,    CLEAR,    CLEAR,0,1,1,PASS'
            '6,0,1,3000,2000,    CLEAR,    CLEAR,0,0,0,PASS'
        )
    else
        expected=(
            '1,1,0,500,2000,VIOLATION,VIOLATION,1,1,1,PASS'
            '2,0,1,1000,2000,VIOLATION,VIOLATION,1,0,0,PASS'
            '3,1,0,1500,2000,VIOLATION,VIOLATION,1,1,1,PASS'
            '4,0,1,2000,2000,    CLEAR,    CLEAR,0,0,0,PASS'
            '5,1,0,2500,2000,    CLEAR,    CLEAR,0,1,1,PASS'
            '6,0,1,3000,2000,    CLEAR,    CLEAR,0,0,0,PASS'
        )
    fi
    local row
    for row in "${expected[@]}"; do
        if ! grep -Fqx "$row" "$file"; then
            printf 'REGRESSION_FAIL %s missing or mismatched row: %s\n' "$file" "$row"
            return 1
        fi
    done
    if [[ $(grep -c '^[1-6],' "$file") -ne 6 ]]; then
        printf 'REGRESSION_FAIL %s does not contain exactly six vectors\n' "$file"
        return 1
    fi
}

printf '%s\n' 'bash run.sh'
version_text="$(iverilog -V 2>&1)"
printf 'TOOL %s\n' "${version_text%%$'\n'*}"

compile_one() {
    local name="$1"
    shift
    printf 'COMPILE %s\n' "$name"
    iverilog -g2012 -Wall "$@" -s tb_hold_window \
        -o "build/${name}.vvp" teaching_ff.sv tb_hold_window.sv || exit 2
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

compile_one normal
compile_one fault -DFAULT_HOLD_BLIND
compile_one rerun

run_one normal NORMAL
run_one fault FAULT
run_one rerun RERUN

printf 'EXIT_CODES normal=%d fault=%d rerun=%d\n' \
       "$normal_rc" "$fault_rc" "$rerun_rc"
printf '%s\n' "normal=$normal_rc fault=$fault_rc rerun=$rerun_rc" > results/exit_codes.txt

if [[ "$normal_rc" -eq 0 && "$fault_rc" -eq 1 && "$rerun_rc" -eq 0 ]] && \
   cmp -s results/normal.csv results/rerun.csv && \
   check_csv results/normal.csv normal && \
   check_csv results/fault.csv fault && \
   check_csv results/rerun.csv normal; then
    printf '%s\n' 'REGRESSION_PASS normal classified 3, blind fault failed, corrected rerun matched normal CSV'
    exit 0
fi

printf '%s\n' 'REGRESSION_FAIL unexpected exit-code combination or rerun CSV mismatch'
exit 1
