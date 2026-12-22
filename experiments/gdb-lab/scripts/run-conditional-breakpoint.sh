#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/conditional-breakpoint"
SCEN="$CTX/scenarios"
PERF_DIR="$CTX/performance"
BIN="$CTX/conditional_breakpoint"
SRC="src/conditional_breakpoint.c"
CFLAGS=(-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer)
PERF_ITERATIONS="${PERF_ITERATIONS:-3000}"
PERF_ROUNDS="${PERF_ROUNDS:-5}"
export CC="${CC:-gcc}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-conditional-breakpoint.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release
printf 'CFLAGS=%s\n' "${CFLAGS[*]}"
printf 'PERF_ITERATIONS=%s PERF_ROUNDS=%s\n' "$PERF_ITERATIONS" "$PERF_ROUNDS"

if ! [[ "$PERF_ITERATIONS" =~ ^[1-9][0-9]*$ ]]; then
    printf 'INVALID_PERF_ITERATIONS=%s\n' "$PERF_ITERATIONS" >&2
    exit 1
fi
if ! [[ "$PERF_ROUNDS" =~ ^[1-9][0-9]*$ ]] || (( PERF_ROUNDS % 2 == 0 )); then
    printf 'PERF_ROUNDS must be a positive odd integer, actual=%s\n' "$PERF_ROUNDS" >&2
    exit 1
fi

rm -rf "$CTX"
mkdir -p "$SCEN" "$PERF_DIR"
"$CC" "${CFLAGS[@]}" -o "$BIN" "$SRC" || {
    printf 'COMPILE_FAILED src=%s\n' "$SRC" >&2
    exit 1
}
if [[ ! -x "$BIN" ]]; then
    printf 'COMPILE_DID_NOT_PRODUCE_EXECUTABLE=%s\n' "$BIN" >&2
    exit 1
fi

FAILURES=0
CHECKS=0

fail() {
    local message="$1"
    printf 'ASSERT_FAILED %s\n' "$message"
    FAILURES=$((FAILURES + 1))
}

pass() {
    local message="$1"
    CHECKS=$((CHECKS + 1))
    printf 'ASSERT_OK %s\n' "$message"
}

assert_contains() {
    local name="$1"
    local pattern="$2"
    if grep -Eq -- "$pattern" "$SCEN/$name.out"; then
        pass "$name contains=$pattern"
    else
        fail "$name missing_regex=$pattern"
    fi
}

assert_fixed() {
    local name="$1"
    local text="$2"
    if grep -Fq -- "$text" "$SCEN/$name.out"; then
        pass "$name fixed=$text"
    else
        fail "$name missing_text=$text"
    fi
}

assert_absent() {
    local name="$1"
    local pattern="$2"
    if grep -Eq -- "$pattern" "$SCEN/$name.out"; then
        fail "$name unexpected_regex=$pattern"
    else
        pass "$name absent=$pattern"
    fi
}

assert_count() {
    local name="$1"
    local pattern="$2"
    local expected="$3"
    local count
    count=$( { grep -Eo -- "$pattern" "$SCEN/$name.out" || true; } | wc -l | tr -d ' ')
    if [[ "$count" -eq "$expected" ]]; then
        pass "$name count=$expected pattern=$pattern"
    else
        fail "$name count expected=$expected actual=$count pattern=$pattern"
    fi
}

assert_after_exact_absent() {
    local name="$1"
    local marker="$2"
    local pattern="$3"
    if awk -v marker="$marker" '$0 == marker { found=1; next } found { print }' \
        "$SCEN/$name.out" | grep -Eq -- "$pattern"; then
        fail "$name unexpected_after marker=$marker pattern=$pattern"
    else
        pass "$name absent_after marker=$marker pattern=$pattern"
    fi
}

run_gdb() {
    local name="$1"
    shift
    local out="$SCEN/$name.out"
    local -a gdb_cmd=(gdb)

    if command -v stdbuf >/dev/null 2>&1; then
        gdb_cmd=(stdbuf -o0 -e0 gdb)
    fi

    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch %s' "$BIN"
    printf ' %q' "$@"
    printf '\n'

    "${gdb_cmd[@]}" -q -nx -batch "$BIN" "${COMMON[@]}" "$@" 2>&1 | tee "$out"
    local rc=${PIPESTATUS[0]}
    printf '[gdb_exit=%d]\n' "$rc"
    printf '%s\n' "$rc" > "$SCEN/$name.rc"

    if [[ "$rc" -eq 0 ]]; then
        pass "$name gdb_exit=0"
    else
        fail "$name gdb_exit expected=0 actual=$rc"
    fi
}

OBSERVE_LINE=$(grep -n -F 'return value + 1;' "$SRC" | head -n 1 | cut -d: -f1)
if [[ "$OBSERVE_LINE" =~ ^[0-9]+$ ]]; then
    pass "observe source line=$OBSERVE_LINE"
else
    fail "cannot locate observe breakpoint line"
fi
OBSERVE_LOC="$SRC:$OBSERVE_LINE"
EXITED='\[Inferior 1 \(process [0-9]+\) exited normally\]'
DONE='CONDITION_DONE iterations=8 total=92'

printf 'OBSERVE_LOC=%s\n' "$OBSERVE_LOC"
printf '\n--- %s ---\n' "$SRC"
nl -ba "$SRC"

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' \
        -ex 'set confirm off' -ex 'set breakpoint pending off' \
        -ex 'set trace-commands on')

assert_program_done() {
    local name="$1"
    assert_fixed "$name" "$DONE"
    assert_contains "$name" "$EXITED"
}

run_gdb evaluation_mode -ex 'show breakpoint condition-evaluation'
assert_contains evaluation_mode 'auto \(currently host\)'

run_gdb modify \
    -ex "break $OBSERVE_LOC" \
    -ex 'condition 1 i == 3' \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'printf "MODIFY_FIRST i=%d value=%d\n", i, value' \
    -ex 'condition 1 i == 5' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'printf "MODIFY_SECOND i=%d value=%d\n", i, value' \
    -ex 'info breakpoints' \
    -ex 'disable 1' \
    -ex 'continue'
assert_fixed modify 'MODIFY_FIRST i=3 value=9'
assert_fixed modify 'MODIFY_SECOND i=5 value=15'
assert_count modify '^Breakpoint 1, observe ' 2
assert_count modify 'stop only if i == 3' 1
assert_count modify 'stop only if i == 5' 2
assert_contains modify 'breakpoint already hit 2 times'
assert_program_done modify

run_gdb clear \
    -ex "break $OBSERVE_LOC" \
    -ex 'condition 1 i == 3' \
    -ex 'run' \
    -ex 'condition 1' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'printf "CLEAR_NEXT_STOP i=%d\n", i' \
    -ex 'info breakpoints' \
    -ex 'disable 1' \
    -ex 'continue'
assert_fixed clear 'CLEAR_NEXT_STOP i=4'
assert_count clear '^Breakpoint 1, observe ' 2
assert_after_exact_absent clear '+condition 1' 'stop only if'
assert_contains clear 'breakpoint already hit 2 times'
assert_program_done clear

run_gdb eval_count \
    -ex "break $OBSERVE_LOC" \
    -ex 'set $eval_count = 0' \
    -ex 'condition 1 ($eval_count = $eval_count + 1, i == 3)' \
    -ex 'run' \
    -ex 'printf "EVAL_AT_TRUE i=%d count=%d\n", i, $eval_count' \
    -ex 'continue' \
    -ex 'printf "EVAL_AT_EXIT count=%d\n", $eval_count' \
    -ex 'info breakpoints'
assert_fixed eval_count 'EVAL_AT_TRUE i=3 count=4'
assert_fixed eval_count 'EVAL_AT_EXIT count=8'
assert_count eval_count '^Breakpoint 1, observe ' 1
assert_contains eval_count 'breakpoint already hit 1 time'
assert_program_done eval_count

run_gdb target_side_effect \
    -ex "break $OBSERVE_LOC" \
    -ex 'condition 1 eval_probe(i) == 3' \
    -ex 'run' \
    -ex 'printf "SIDE_EFFECT_STOP i=%d target_eval_calls=%d\n", i, gdb_eval_calls' \
    -ex 'disable 1' \
    -ex 'continue'
assert_fixed target_side_effect 'SIDE_EFFECT_STOP i=3 target_eval_calls=4'
assert_count target_side_effect '^Breakpoint 1, observe ' 1
assert_fixed target_side_effect 'CONDITION_DONE iterations=8 total=92 gdb_eval_calls=4'
assert_contains target_side_effect "$EXITED"

run_gdb invalid_definition \
    -ex "break $OBSERVE_LOC" \
    -ex 'condition 1 i == 3' \
    -ex 'condition 1 no_such_symbol_xyz == 1' \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'printf "INVALID_OLD_CONDITION_STOP i=%d\n", i' \
    -ex 'disable 1' \
    -ex 'continue'
assert_fixed invalid_definition 'No symbol "no_such_symbol_xyz" in current context.'
assert_fixed invalid_definition 'INVALID_OLD_CONDITION_STOP i=3'
assert_count invalid_definition 'stop only if i == 3' 1
assert_absent invalid_definition 'stop only if no_such_symbol_xyz'
assert_program_done invalid_definition

run_gdb scope \
    -ex "break $OBSERVE_LOC" \
    -ex 'condition 1 caller_only == 41' \
    -ex 'condition 1 iteration == 3' \
    -ex 'condition 1 i == 0' \
    -ex 'run' \
    -ex 'frame 1' \
    -ex 'printf "CALLER_FRAME caller_only=%d\n", caller_only' \
    -ex 'condition 1 caller_only == 41' \
    -ex 'info breakpoints' \
    -ex 'disable 1' \
    -ex 'continue'
assert_count scope 'No symbol "caller_only" in current context\.' 2
assert_fixed scope 'No symbol "iteration" in current context.'
assert_fixed scope 'CALLER_FRAME caller_only=41'
assert_contains scope '#1 .* in main .* at src/conditional_breakpoint\.c:31'
assert_count scope 'stop only if i == 0' 1
assert_program_done scope

run_gdb runtime_error \
    -ex "break $OBSERVE_LOC" \
    -ex 'condition 1 i / (i - i) == 1' \
    -ex 'run' \
    -ex 'printf "RUNTIME_ERROR_STOP i=%d\n", i' \
    -ex 'condition 1' \
    -ex 'disable 1' \
    -ex 'continue'
assert_fixed runtime_error 'Error in testing condition for breakpoint 1:'
assert_fixed runtime_error 'Division by zero'
assert_fixed runtime_error 'RUNTIME_ERROR_STOP i=0'
assert_count runtime_error '^Breakpoint 1, observe ' 1
assert_program_done runtime_error

run_gdb forced_invalid \
    -ex "break $OBSERVE_LOC" \
    -ex 'condition -force 1 caller_only == 41' \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'info breakpoints' \
    -ex 'condition 1' \
    -ex 'info breakpoints'
assert_contains forced_invalid 'warning: failed to validate condition at location 1\.1, disabling:'
assert_fixed forced_invalid 'No symbol "caller_only" in current context.'
assert_contains forced_invalid '1\.1[[:space:]]+N\*[[:space:]]+0x[0-9a-f]+ in observe'
assert_fixed forced_invalid '(*): Breakpoint condition is invalid at this location.'
assert_count forced_invalid '^Breakpoint 1, observe ' 0
assert_fixed forced_invalid "$DONE"
assert_contains forced_invalid "$EXITED"
assert_fixed forced_invalid "Breakpoint 1's condition is now valid at location 1, enabling."

EXPECTED_TOTAL=$(( 3 * PERF_ITERATIONS * (PERF_ITERATIONS - 1) / 2 + PERF_ITERATIONS ))
LAST_I=$(( PERF_ITERATIONS - 1 ))

cat > "$PERF_DIR/none.gdb" <<EOF
set pagination off
set debuginfod enabled off
set confirm off
run $PERF_ITERATIONS
printf "PERF_SCENARIO_END mode=none\n"
EOF

cat > "$PERF_DIR/unconditional.gdb" <<EOF
set pagination off
set debuginfod enabled off
set confirm off
break $OBSERVE_LOC
commands 1
silent
continue
end
run $PERF_ITERATIONS
printf "PERF_SCENARIO_END mode=unconditional\n"
EOF

cat > "$PERF_DIR/false.gdb" <<EOF
set pagination off
set debuginfod enabled off
set confirm off
break $OBSERVE_LOC
condition 1 i < 0
run $PERF_ITERATIONS
printf "PERF_SCENARIO_END mode=false\n"
EOF

cat > "$PERF_DIR/last.gdb" <<EOF
set pagination off
set debuginfod enabled off
set confirm off
break $OBSERVE_LOC
condition 1 i == $LAST_I
run $PERF_ITERATIONS
disable 1
continue
printf "PERF_SCENARIO_END mode=last\n"
EOF

PERF_TSV="$PERF_DIR/samples.tsv"
: > "$PERF_TSV"
printf '\n===== WALL_CLOCK_ROUNDS iterations=%d rounds=%d =====\n' "$PERF_ITERATIONS" "$PERF_ROUNDS"

for ((round = 1; round <= PERF_ROUNDS; ++round)); do
    for mode in none unconditional false last; do
        out="$PERF_DIR/$mode-$round.out"
        start_ns=$(date +%s%N)
        gdb -q -nx -batch -x "$PERF_DIR/$mode.gdb" "$BIN" > "$out" 2>&1
        rc=$?
        end_ns=$(date +%s%N)
        elapsed_ms=$(( (end_ns - start_ns) / 1000000 ))
        printf '%s %d %d %d\n' "$mode" "$round" "$elapsed_ms" "$rc" >> "$PERF_TSV"
        printf 'PERF_SAMPLE mode=%s round=%d elapsed_ms=%d gdb_exit=%d\n' \
            "$mode" "$round" "$elapsed_ms" "$rc"

        if [[ "$rc" -eq 0 ]]; then
            pass "perf $mode round=$round gdb_exit=0"
        else
            fail "perf $mode round=$round gdb_exit=$rc"
            tail -n 20 "$out"
        fi
        if grep -Fq "CONDITION_DONE iterations=$PERF_ITERATIONS total=$EXPECTED_TOTAL gdb_eval_calls=0" "$out"; then
            pass "perf $mode round=$round program_done"
        else
            fail "perf $mode round=$round unexpected_program_output"
            tail -n 20 "$out"
        fi
        if grep -Eq "$EXITED" "$out"; then
            pass "perf $mode round=$round inferior_exited"
        else
            fail "perf $mode round=$round missing_exit"
        fi

        stop_count=$( { grep -Ec '^Breakpoint 1, observe ' "$out" || true; } )
        expected_stops=0
        if [[ "$mode" == "last" ]]; then
            expected_stops=1
        fi
        if [[ "$stop_count" -eq "$expected_stops" ]]; then
            pass "perf $mode round=$round stops=$expected_stops"
        else
            fail "perf $mode round=$round stops expected=$expected_stops actual=$stop_count"
        fi
    done
done

for mode in none unconditional false last; do
    mapfile -t values < <(awk -v m="$mode" '$1 == m { print $3 }' "$PERF_TSV" | sort -n)
    count=${#values[@]}
    if [[ "$count" -eq "$PERF_ROUNDS" ]]; then
        min_ms=${values[0]}
        median_ms=${values[$((count / 2))]}
        max_ms=${values[$((count - 1))]}
        printf 'PERF_SUMMARY mode=%s rounds=%d min_ms=%d median_ms=%d max_ms=%d\n' \
            "$mode" "$count" "$min_ms" "$median_ms" "$max_ms"
    else
        fail "perf summary $mode samples expected=$PERF_ROUNDS actual=$count"
    fi
done

printf '\nALL_CONDITIONAL_BREAKPOINT_ASSERTIONS checks=%d failures=%d\n' "$CHECKS" "$FAILURES"
if [[ "$FAILURES" -ne 0 ]]; then
    printf 'CONDITIONAL_BREAKPOINT_FAILED failure_count=%d check_count=%d\n' "$FAILURES" "$CHECKS"
    exit 1
fi
date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf 'FAILURE_COUNT=0 CHECK_COUNT=%d\n' "$CHECKS"
printf 'SUMMARY evaluation_count target_side_effect modify clear invalid_definition scope runtime_error force perf_rounds=%d\n' "$PERF_ROUNDS"
exit 0
