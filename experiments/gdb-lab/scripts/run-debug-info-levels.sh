#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
BUILD="$ROOT/build/debug-info-levels"
SRC="$ROOT/src/debug_info_levels.c"
OUT="$BUILD/gdb"
CC_BIN="${CC:-gcc}"
READELF_BIN="${READELF:-readelf}"
FAILURES=0
CASE_NAME=""
LAST_RC=0

fail() {
    echo "ASSERT_FAIL[$CASE_NAME]: $*"
    FAILURES=$((FAILURES + 1))
}

expect_contains() {
    local text=$1
    if grep -Fq -- "$text" "$OUT/$CASE_NAME.log"; then
        echo "ASSERT_OK[$CASE_NAME] contains: $text"
    else
        fail "missing text: $text"
    fi
}

expect_any_contains() {
    local label=$1
    shift
    local text
    for text in "$@"; do
        if grep -Fq -- "$text" "$OUT/$CASE_NAME.log"; then
            echo "ASSERT_OK[$CASE_NAME] $label: $text"
            return 0
        fi
    done
    fail "$label; none of the expected texts were found: $*"
}

expect_not_contains() {
    local text=$1
    if grep -Fq -- "$text" "$OUT/$CASE_NAME.log"; then
        fail "unexpected text: $text"
    else
        echo "ASSERT_OK[$CASE_NAME] absent: $text"
    fi
}

expect_regex() {
    local pattern=$1
    if grep -Eq -- "$pattern" "$OUT/$CASE_NAME.log"; then
        echo "ASSERT_OK[$CASE_NAME] regex: $pattern"
    else
        fail "missing regex: $pattern"
    fi
}

expect_between_contains() {
    local label=$1
    local start_marker=$2
    local end_marker=$3
    local text=$4
    if awk -v start="$start_marker" -v end="$end_marker" '
        $0 == start { inside=1; next }
        $0 == end { inside=0 }
        inside { print }
    ' "$OUT/$CASE_NAME.log" | grep -Fq -- "$text"; then
        echo "ASSERT_OK[$CASE_NAME] $label: $text"
    else
        fail "$label; missing between $start_marker and $end_marker: $text"
    fi
}

expect_macro_absence() {
    local macro=$1
    if grep -F -- "$macro" "$OUT/$CASE_NAME.log" \
        | grep -Fq -e 'No macro definition' -e 'No macro information defined' -e 'No macro support' -e 'has no definition as a C/C++ preprocessor macro'; then
        echo "ASSERT_OK[$CASE_NAME] $macro has no macro definition diagnostic"
    else
        fail "missing macro absence diagnostic for $macro"
    fi
}

expect_breakpoint_hit() {
    if grep -Eq '^Breakpoint 1, (0x[0-9a-f]+ in )?observe_debug_info' "$OUT/$CASE_NAME.log"; then
        echo "ASSERT_OK[$CASE_NAME] stopped at observe_debug_info"
    else
        fail 'did not stop at observe_debug_info'
    fi
}

numeric_assert() {
    local actual=$1
    local operator=$2
    local expected=$3
    local message=$4
    local ok=0
    case "$operator" in
        -eq) (( actual == expected )) && ok=1 ;;
        -gt) (( actual > expected )) && ok=1 ;;
        *) echo "INTERNAL_BAD_OPERATOR $operator"; exit 2 ;;
    esac
    if (( ok )); then
        echo "ASSERT_OK[$CASE_NAME] $message: $actual $operator $expected"
    else
        fail "$message: actual=$actual expected=$operator$expected"
    fi
}

section_size_hex() {
    local binary=$1
    local prefix=$2
    "$READELF_BIN" -SW "$binary" | awk -v prefix="$prefix" '
        {
            for (i = 1; i <= NF; i++) {
                if (index($i, prefix) == 1) {
                    print $(i + 4)
                }
            }
        }'
}

total_section_size() {
    local binary=$1
    local prefix=$2
    local total=0
    local hex
    while read -r hex; do
        [[ -n "$hex" ]] || continue
        total=$((total + 16#$hex))
    done < <(section_size_hex "$binary" "$prefix")
    printf '%d\n' "$total"
}

has_section() {
    local binary=$1
    local section=$2
    "$READELF_BIN" -SW "$binary" | awk -v section="$section" '
        {
            for (i = 1; i <= NF; i++) {
                if ($i == section) {
                    found = 1
                }
            }
        }
        END { exit(found ? 0 : 1) }'
}

run_gdb_case() {
    CASE_NAME=$1
    local binary=$2
    shift 2
    printf '\n===== GDB CASE %s =====\n' "$CASE_NAME"
    printf '$ gdb -q -nx -batch %s ...\n' "${binary#$ROOT/}"
    gdb -q -nx -batch "$binary" \
        -ex 'set pagination off' \
        -ex 'set confirm off' \
        -ex 'break observe_debug_info' \
        -ex 'run' \
        -ex 'printf "\n--- SOURCE ---\n"' \
        -ex 'info source' \
        -ex 'info line' \
        -ex 'printf "\n--- BACKTRACE ---\n"' \
        -ex 'bt 2' \
        -ex 'printf "\n--- OBSERVE FRAME ARGS ---\n"' \
        -ex 'info args' \
        -ex 'up' \
        -ex 'printf "\n--- CALLER LOCALS ---\n"' \
        -ex 'info locals' \
        -ex 'print input' \
        -ex 'print local_value' \
        -ex 'print scaled_value' \
        -ex 'print record' \
        -ex 'print record.value' \
        -ex 'ptype struct debug_record' \
        -ex 'printf "\n--- MACROS ---\n"' \
        -ex 'info macro SAMPLE_SCALE' \
        -ex 'macro expand SAMPLE_SCALE(7)' \
        -ex 'info macro SAMPLE_LABEL' \
        >"$OUT/$CASE_NAME.log" 2>&1
    LAST_RC=$?
    cat "$OUT/$CASE_NAME.log"
    printf '[gdb_exit=%d]\n' "$LAST_RC"
    expect_breakpoint_hit
    expect_not_contains 'exited normally'
}

echo '$ bash scripts/run-debug-info-levels.sh'
date -u '+UTC_TIME=%Y-%m-%dT%H:%M:%SZ'
printf 'HOST_ARCH='; uname -m
printf '\n--- OS ---\n'
grep -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release
printf '\n--- TOOL VERSIONS ---\n'
gdb --version | head -n 1
"$CC_BIN" --version | head -n 1
"$READELF_BIN" --version | head -n 1
make --version | head -n 1

rm -rf "$BUILD"
mkdir -p "$OUT"

NAMES=(none g0 g1 g2 default g3 ggdb ggdb3 o2g2)
DEBUG_FLAGS=('' '-g0' '-g1' '-g2' '-g' '-g3' '-ggdb' '-ggdb3' '-g2')
OPT_FLAGS=('-O0' '-O0' '-O0' '-O0' '-O0' '-O0' '-O0' '-O0' '-O2')

printf '\n===== BUILD AND FILE MEASUREMENTS =====\n'
printf 'COMMON_WARNINGS=-Wall -Wextra -fno-omit-frame-pointer; all binaries linked directly from one C file and not stripped\n'
for i in "${!NAMES[@]}"; do
    name=${NAMES[$i]}
    opt=${OPT_FLAGS[$i]}
    debug=${DEBUG_FLAGS[$i]}
    bin="$BUILD/$name.elf"
    printf '\n--- BUILD %s opt=%s debug=%s ---\n' "$name" "$opt" "${debug:-<none>}"
    printf '$ %s %s -Wall -Wextra -fno-omit-frame-pointer %s -o %s %s\n' \
        "$CC_BIN" "$opt" "$debug" "${bin#$ROOT/}" "${SRC#$ROOT/}"
    "$CC_BIN" "$opt" -Wall -Wextra -fno-omit-frame-pointer $debug \
        -o "$bin" "$SRC"
    rc=$?
    if [[ $rc -ne 0 ]]; then
        echo "UNEXPECTED_COMPILE_FAILURE[$name] rc=$rc"
        exit 1
    fi
    file_bytes=$(stat -c '%s' "$bin")
    debug_bytes=$(total_section_size "$bin" '.debug_')
    symtab_bytes=$(total_section_size "$bin" '.symtab')
    size_fields=$(size "$bin" | awk 'NR == 2 {print $1, $2, $3}')
    read -r text_bytes data_bytes bss_bytes <<<"$size_fields"
    printf 'SIZE_SUMMARY name=%s file=%d debug_sections=%d symtab=%d text=%s data=%s bss=%s stripped=no\n' \
        "$name" "$file_bytes" "$debug_bytes" "$symtab_bytes" \
        "$text_bytes" "$data_bytes" "$bss_bytes"
    printf 'DEBUG_SECTIONS name=%s\n' "$name"
    "$READELF_BIN" -SW "$bin" | awk '{
        for (i = 1; i <= NF; i++) {
            if ($i ~ /^\.(debug_|zdebug_|symtab|strtab)/) {
                print
            }
        }
    }'

    CASE_NAME="$name"
    numeric_assert "$file_bytes" -gt 0 'executable size'
    if [[ "$name" == none || "$name" == g0 ]]; then
        numeric_assert "$debug_bytes" -eq 0 'debug section bytes'
        if has_section "$bin" '.debug_info'; then
            fail 'unexpected .debug_info section'
        else
            echo "ASSERT_OK[$name] .debug_info absent"
        fi
    else
        numeric_assert "$debug_bytes" -gt 0 'debug section bytes'
        if ! has_section "$bin" '.debug_info'; then
            fail 'missing .debug_info section'
        else
            echo "ASSERT_OK[$name] .debug_info present"
        fi
    fi

    printf 'RUN_CHECK name=%s\n' "$name"
    run_output=$("$bin")
    run_rc=$?
    printf '%s\n[run_exit=%d]\n' "$run_output" "$run_rc"
    if [[ "$run_output" == 'DEBUG_INFO_RUN label=debug-info-levels result=98' && "$run_rc" -eq 0 ]]; then
        echo "ASSERT_OK[$name] unchanged sample output and exit 0"
    else
        fail 'runtime output or exit status differs'
    fi
done

printf '\n===== GDB LEVEL COMPARISON =====\n'
for name in "${NAMES[@]}"; do
    run_gdb_case "$name" "$BUILD/$name.elf"
done

for name in none g0; do
    CASE_NAME=$name
    expect_between_contains 'up reaches caller' \
        '--- OBSERVE FRAME ARGS ---' '--- CALLER LOCALS ---' 'inspect_debug_info'
    expect_between_contains 'caller locals without debug info' \
        '--- CALLER LOCALS ---' '--- MACROS ---' 'No symbol table info available.'
    expect_contains 'No current source file.'
    expect_contains 'No line number information available.'
    expect_not_contains 'local_value = 18'
done

for name in g1; do
    CASE_NAME=$name
    expect_between_contains 'up reaches caller' \
        '--- OBSERVE FRAME ARGS ---' '--- CALLER LOCALS ---' 'inspect_debug_info'
    expect_between_contains 'g1 caller locals omission' \
        '--- CALLER LOCALS ---' '--- MACROS ---' 'No locals.'
    expect_not_contains 'local_value = 18'
    expect_not_contains 'record = {kind = 1, value = 40}'
    expect_contains 'No struct type named debug_record.'
    expect_contains 'Current source file is'
done

for name in g2 default g3 ggdb ggdb3 o2g2; do
    CASE_NAME=$name
    expect_breakpoint_hit
done

for name in g2 default g3 ggdb ggdb3; do
    CASE_NAME=$name
    expect_contains 'local_value = 18'
    expect_contains 'scaled_value = 22'
    expect_contains 'record = {kind = 1, value = 40}'
    expect_contains 'struct debug_record {'
done

for name in none g0 g1 g2 default ggdb o2g2; do
    CASE_NAME=$name
    for macro in SAMPLE_SCALE SAMPLE_LABEL; do
        expect_not_contains "#define $macro"
        expect_macro_absence "$macro"
    done
done

for name in g3 ggdb3; do
    CASE_NAME=$name
    expect_contains '#define SAMPLE_SCALE(x) ((x) * 3 + 1)'
    expect_contains '((7) * 3 + 1)'
    expect_contains '#define SAMPLE_LABEL "debug-info-levels"'
done

# Collect exact sizes again for relational assertions and a compact summary.
declare -A FILE_SIZE DEBUG_SIZE
printf '\n===== MACHINE SUMMARY =====\n'
for name in "${NAMES[@]}"; do
    bin="$BUILD/$name.elf"
    file_bytes=$(stat -c '%s' "$bin")
    debug_bytes=$(total_section_size "$bin" '.debug_')
    FILE_SIZE[$name]=$file_bytes
    DEBUG_SIZE[$name]=$debug_bytes
    printf 'MEASURE %s file_bytes=%d debug_bytes=%d\n' "$name" "$file_bytes" "$debug_bytes"
done

CASE_NAME=relations
numeric_assert "${FILE_SIZE[g2]}" -eq "${FILE_SIZE[default]}" 'bare -g and -g2 linked file bytes'
numeric_assert "${DEBUG_SIZE[g3]}" -gt "${DEBUG_SIZE[g2]}" 'g3 adds macro information bytes'
if has_section "$BUILD/g3.elf" '.debug_macro'; then
    echo 'ASSERT_OK[relations] g3 has .debug_macro'
else
    fail 'g3 lacks .debug_macro'
fi
if has_section "$BUILD/g2.elf" '.debug_macro'; then
    fail 'g2 unexpectedly has .debug_macro'
else
    echo 'ASSERT_OK[relations] g2 has no .debug_macro'
fi

printf '\n===== OPTIMIZATION BOUNDARY (separate from -g) =====\n'
CASE_NAME=o2g2
printf 'O2_G2_NOTE=at the observe call, live values remain printable; this does not guarantee every local has a location\n'
expect_regex 'Current source file is .*src/debug_info_levels\.c'
expect_contains '#0  observe_debug_info'
expect_contains 'struct debug_record {'
expect_not_contains '#define SAMPLE_SCALE'

CASE_NAME=o2g2-opt
printf '\n--- GDB CASE %s: optimized_local_probe ---\n' "$CASE_NAME"
gdb -q -nx -batch "$BUILD/o2g2.elf" \
    -ex 'set pagination off' \
    -ex 'break optimized_local_probe' \
    -ex 'run' \
    -ex 'info source' \
    -ex 'info args' \
    -ex 'info locals' \
    -ex 'print kept' \
    -ex 'print gone' \
    >"$OUT/$CASE_NAME.log" 2>&1
LAST_RC=$?
cat "$OUT/$CASE_NAME.log"
printf '[gdb_exit=%d]\n' "$LAST_RC"
expect_regex '^Breakpoint 1, .*optimized_local_probe'
expect_contains 'gone = <optimized out>'
expect_contains '$2 = <optimized out>'
expect_regex 'Current source file is .*src/debug_info_levels\.c'
echo 'O2_OBSERVATION=-g2 retains source information, but optimized local storage and liveness can make values unavailable'

printf '\nFAILURES=%d\n' "$FAILURES"
if [[ "$FAILURES" -ne 0 ]]; then
    echo "ALL_DEBUG_INFO_ASSERTIONS_FAILED count=$FAILURES"
    exit 1
fi
echo 'ALL_DEBUG_INFO_ASSERTIONS_PASSED'
