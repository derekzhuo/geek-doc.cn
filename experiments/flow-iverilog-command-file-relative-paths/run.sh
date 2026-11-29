#!/usr/bin/env bash
set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
BUILD="$ROOT/build"
PLACEHOLDER='$ROOT'
EXPECTED_FIRST_ERROR='demo/rtl/path_probe.v: No such file or directory'
mkdir -p "$BUILD"

version=$(iverilog -V 2>&1)
printf 'tool=%s\n' "${version%%$'\n'*}"
printf 'experiment_root=%s\n' '$ROOT'
printf 'command_file=%s\n' '$ROOT/demo/config/relative.f'

failures=0
negative_cases=0
first_error_assertions_passed=0

stable_stream() {
    local line stable_line
    while IFS= read -r line || [ -n "$line" ]; do
        stable_line=${line//"$ROOT"/$PLACEHOLDER}
        printf '%s\n' "$stable_line"
    done
}

stable_path() {
    local value=$1
    printf '%s' "${value//"$ROOT"/$PLACEHOLDER}"
}

run_case() {
    name=$1
    workdir=$2
    command_file=$3
    expected=$4
    output="$BUILD/$name.vvp"
    compile_log="$BUILD/$name.compile.tmp"
    sim_log="$BUILD/$name.sim.tmp"

    rm -f "$output" "$compile_log" "$sim_log"
    printf '\n===== %s =====\n' "$name"
    printf 'cwd=%s\n' "$(stable_path "$workdir")"
    printf 'command=iverilog -g2012 -s tb_path_probe -o <absolute-output> -f %s\n' \
        "$(stable_path "$command_file")"

    (
        cd "$workdir" || exit 125
        iverilog -g2012 -s tb_path_probe -o "$output" -f "$command_file"
    ) > "$compile_log" 2>&1
    rc=$?
    stable_stream < "$compile_log"
    printf 'compile_exit_code=%s\n' "$rc"

    first_error=
    while IFS= read -r line || [ -n "$line" ]; do
        if [ -n "$line" ]; then
            first_error=$line
            break
        fi
    done < "$compile_log"
    if [ -n "$first_error" ]; then
        printf 'first_error=%s\n' "$(stable_path "$first_error")"
    fi

    if [ "$rc" -eq 0 ]; then
        vvp "$output" > "$sim_log" 2>&1
        sim_rc=$?
        stable_stream < "$sim_log"
        printf 'vvp_exit_code=%s\n' "$sim_rc"
    else
        sim_rc=not_run
        printf 'vvp_exit_code=not_run\n'
    fi

    if [ "$expected" = pass ]; then
        if [ "$rc" -ne 0 ] || [ "$sim_rc" != 0 ]; then
            printf 'expectation=PASS observed=FAIL\n'
            failures=$((failures + 1))
        else
            printf 'expectation=PASS observed=PASS\n'
        fi
    else
        negative_cases=$((negative_cases + 1))
        printf 'expected_first_error=%s\n' "$EXPECTED_FIRST_ERROR"
        if [ "$rc" -eq 0 ]; then
            printf 'first_error_assertion=NOT_APPLICABLE\n'
            printf 'expectation=COMPILE_FAIL observed=FAIL\n'
            failures=$((failures + 1))
        elif [[ "$first_error" != *"$EXPECTED_FIRST_ERROR"* ]]; then
            printf 'first_error_assertion=FAIL\n'
            printf 'expectation=COMPILE_FAIL observed=FAIL\n'
            failures=$((failures + 1))
        else
            first_error_assertions_passed=$((first_error_assertions_passed + 1))
            printf 'first_error_assertion=PASS\n'
            printf 'expectation=COMPILE_FAIL observed=PASS\n'
        fi
    fi

    rm -f "$compile_log" "$sim_log"
}

run_case root_relative "$ROOT" demo/config/relative.f pass
run_case command_dir_relative "$ROOT/demo/config" relative.f fail
run_case outside_relative "$ROOT/demo/outside" ../config/relative.f fail
run_case command_dir_absolute_f_relative_entries "$ROOT/demo/config" "$ROOT/demo/config/relative.f" fail
run_case outside_absolute_f_relative_entries "$ROOT/demo/outside" "$ROOT/demo/config/relative.f" fail

absolute_file="$BUILD/absolute.f"
printf '# Generated with absolute source paths.\n' > "$absolute_file"
printf '%s\n%s\n' \
    "$ROOT/demo/rtl/path_probe.v" \
    "$ROOT/demo/tb/tb_path_probe.v" >> "$absolute_file"
printf '\n===== generated_absolute_file =====\n'
printf 'absolute_file=%s\n' "$(stable_path "$absolute_file")"
printf 'absolute_source_1=%s\n' '$ROOT/demo/rtl/path_probe.v'
printf 'absolute_source_2=%s\n' '$ROOT/demo/tb/tb_path_probe.v'

run_case root_absolute "$ROOT" "$absolute_file" pass
run_case command_dir_absolute "$ROOT/demo/config" "$absolute_file" pass
run_case outside_absolute "$ROOT/demo/outside" "$absolute_file" pass

printf '\n===== SUMMARY =====\n'
printf 'negative_cases=%s\n' "$negative_cases"
printf 'first_error_assertions_passed=%s\n' "$first_error_assertions_passed"
printf 'unexpected_results=%s\n' "$failures"
if [ "$failures" -ne 0 ] || [ "$negative_cases" -ne 4 ] || [ "$first_error_assertions_passed" -ne 4 ]; then
    printf 'RUN_EXIT_CODE=1\n'
    exit 1
fi
printf 'RUN_EXIT_CODE=0\n'
exit 0
