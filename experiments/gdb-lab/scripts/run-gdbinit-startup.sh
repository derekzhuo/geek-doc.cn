#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
BUILD="$ROOT/build"
BIN="$BUILD/invocation_options"
LAB="$BUILD/gdbinit-startup"
HOME_DIR="$LAB/home"
XDG_DIR="$LAB/xdg"
PROJECT_A="$LAB/project-a"
PROJECT_B="$LAB/project-b"
OUT="$LAB/output"
AUTO_DIR="$LAB/auto-load"
FIXTURES="$ROOT/scripts/gdbinit"
FAILURES=0
CASE_NAME=""
LAST_RC=0

run_ok() {
    printf '\n$'
    printf ' %q' "$@"
    printf '\n'
    "$@"
    local rc=$?
    printf '[exit=%d]\n' "$rc"
    if [[ "$rc" -ne 0 ]]; then
        echo "UNEXPECTED_FAILURE command=$1 rc=$rc"
        exit 1
    fi
}

fail() {
    echo "ASSERT_FAIL[$CASE_NAME]: $*"
    FAILURES=$((FAILURES + 1))
}

expect_rc() {
    local expected=$1
    if [[ "$LAST_RC" -eq "$expected" ]]; then
        echo "ASSERT_OK[$CASE_NAME] rc=$expected"
    else
        fail "expected rc=$expected, got $LAST_RC"
    fi
}

expect_contains() {
    local text=$1
    if grep -Fq -- "$text" "$OUT/$CASE_NAME.log"; then
        echo "ASSERT_OK[$CASE_NAME] contains: $text"
    else
        fail "missing text: $text"
    fi
}

expect_not_contains() {
    local text=$1
    if grep -Fq -- "$text" "$OUT/$CASE_NAME.log"; then
        fail "unexpected text: $text"
    else
        echo "ASSERT_OK[$CASE_NAME] absent: $text"
    fi
}

expect_markers() {
    local expected=("$@")
    local actual=()
    mapfile -t actual < <(grep -E '^[A-Z][A-Z0-9_]+$' "$OUT/$CASE_NAME.log" || true)
    if [[ "${actual[*]}" == "${expected[*]}" ]]; then
        echo "ASSERT_OK[$CASE_NAME] markers: ${actual[*]}"
    else
        printf 'EXPECTED_MARKERS=%s\n' "${expected[*]}"
        printf 'ACTUAL_MARKERS=%s\n' "${actual[*]}"
        fail "marker sequence mismatch"
    fi
}

run_case() {
    CASE_NAME=$1
    local cwd=$2
    shift 2
    CASE_CWD=$cwd
    printf '\n===== CASE %s =====\n' "$CASE_NAME"
    printf 'CWD=%s\n' "${cwd#$ROOT/}"
    printf '$ HOME=%s XDG_CONFIG_HOME=%s gdb' "$HOME_DIR" "$XDG_DIR"
    printf ' %q' "$@"
    printf '\n'
    (
        cd "$cwd" || exit 99
        HOME="$HOME_DIR" XDG_CONFIG_HOME="$XDG_DIR" gdb "$@"
    ) >"$OUT/$CASE_NAME.log" 2>&1
    LAST_RC=$?
    cat "$OUT/$CASE_NAME.log"
    printf '[exit=%d]\n' "$LAST_RC"
}

echo '$ bash scripts/run-gdbinit-startup.sh'
date -u '+UTC_TIME=%Y-%m-%dT%H:%M:%SZ'
uname -m
run_ok cat /etc/os-release
run_ok gdb --version
run_ok gcc --version
run_ok ldd --version

rm -rf "$LAB"
mkdir -p "$HOME_DIR" "$XDG_DIR" "$PROJECT_A" "$PROJECT_B" "$OUT" "$LAB/safe-empty"
cp "$FIXTURES/user.gdb" "$HOME_DIR/.gdbinit"
cp "$FIXTURES/project-a.gdb" "$PROJECT_A/.gdbinit"
cp "$FIXTURES/project-b.gdb" "$PROJECT_B/.gdbinit"
rm -f "$BIN"
run_ok make gdbinit

SYSTEM_MARK=()
if grep -q 'gdb-lab-gdbinit-system' /etc/gdb/gdbinit 2>/dev/null; then
    SYSTEM_MARK=(INIT_SYSTEM)
    echo 'SYSTEM_INIT_FIXTURE=active'
else
    echo 'SYSTEM_INIT_FIXTURE=inactive; system marker assertions will be omitted'
fi

echo
echo '===== 1. system, user, early options, project, normal options ====='
run_case init-order "$PROJECT_A" \
    -q -batch \
    -ix "$FIXTURES/early.gdb" \
    -iex 'printf "INIT_IEX\n"' \
    -iex "add-auto-load-safe-path $PROJECT_A" \
    -ex 'printf "INIT_EX\n"' \
    -x "$FIXTURES/late.gdb"
expect_rc 0
expect_markers "${SYSTEM_MARK[@]}" INIT_USER INIT_IX INIT_IEX INIT_PROJECT_A INIT_EX INIT_X

echo
echo '===== 2. -nx and -n exclude init files but not explicit -ix/-iex/-x/-ex ====='
run_case nx-explicit-options "$PROJECT_A" \
    -q -nx -batch \
    -ix "$FIXTURES/early.gdb" \
    -iex 'printf "INIT_IEX\n"' \
    -ex 'printf "INIT_EX\n"' \
    -x "$FIXTURES/late.gdb"
expect_rc 0
expect_markers INIT_IX INIT_IEX INIT_EX INIT_X
expect_not_contains INIT_USER
expect_not_contains INIT_PROJECT_A

run_case n-alias "$PROJECT_A" \
    -q -n -batch -ex 'printf "INIT_N_ALIAS\n"'
expect_rc 0
expect_markers INIT_N_ALIAS
expect_not_contains INIT_USER
expect_not_contains INIT_PROJECT_A

echo
echo '===== 3. -nh skips user init only ====='
run_case nh-user-only "$PROJECT_A" \
    -q -nh -batch \
    -iex "add-auto-load-safe-path $PROJECT_A" \
    -ex 'printf "INIT_EX\n"'
expect_rc 0
expect_markers "${SYSTEM_MARK[@]}" INIT_PROJECT_A INIT_EX
expect_not_contains INIT_USER

echo
echo '===== 4. an existing project .gdbinit is declined without trust ====='
run_case project-default-denied "$PROJECT_A" \
    -q -batch -ex 'printf "AFTER_EX\n"'
expect_rc 0
expect_markers "${SYSTEM_MARK[@]}" INIT_USER AFTER_EX
expect_contains 'auto-loading has been declined'
expect_contains 'auto-load safe-path'
expect_not_contains INIT_PROJECT_A

run_case ex-add-safe-path-too-late "$PROJECT_A" \
    -q -batch \
    -ex "add-auto-load-safe-path $PROJECT_A" \
    -ex 'printf "AFTER_EX\n"'
expect_rc 0
expect_markers "${SYSTEM_MARK[@]}" INIT_USER AFTER_EX
expect_contains 'auto-loading has been declined'
expect_not_contains INIT_PROJECT_A

run_case iex-add-directory-before-project "$PROJECT_A" \
    -q -batch \
    -iex "add-auto-load-safe-path $PROJECT_A" \
    -ex 'printf "AFTER_EX\n"'
expect_rc 0
expect_markers "${SYSTEM_MARK[@]}" INIT_USER INIT_PROJECT_A AFTER_EX
expect_not_contains 'auto-loading has been declined'

echo
echo '===== 5. a file entry is narrower than a directory entry ====='
run_case iex-add-exact-file "$PROJECT_A" \
    -q -batch \
    -iex "add-auto-load-safe-path $PROJECT_A/.gdbinit" \
    -ex 'printf "AFTER_EX\n"'
expect_rc 0
expect_markers "${SYSTEM_MARK[@]}" INIT_USER INIT_PROJECT_A AFTER_EX

run_case exact-file-does-not-cover-sibling "$PROJECT_B" \
    -q -batch \
    -iex "add-auto-load-safe-path $PROJECT_A/.gdbinit" \
    -ex 'printf "AFTER_EX\n"'
expect_rc 0
expect_markers "${SYSTEM_MARK[@]}" INIT_USER AFTER_EX
expect_contains 'auto-loading has been declined'
expect_not_contains INIT_PROJECT_B

echo
echo '===== 6. explicit source is not the same as automatic approval ====='
run_case explicit-source-after-denial "$PROJECT_A" \
    -q -nx -batch \
    -ex 'printf "BEFORE_SOURCE\n"' \
    -ex 'source ./.gdbinit' \
    -ex 'printf "AFTER_SOURCE\n"'
expect_rc 0
expect_markers BEFORE_SOURCE INIT_PROJECT_A AFTER_SOURCE

run_case local-gdbinit-off "$PROJECT_A" \
    -q -batch \
    -iex "add-auto-load-safe-path $PROJECT_A" \
    -iex 'set auto-load local-gdbinit off' \
    -ex 'show auto-load local-gdbinit' \
    -ex 'printf "AFTER_EX\n"'
expect_rc 0
expect_markers "${SYSTEM_MARK[@]}" INIT_USER AFTER_EX
expect_contains 'off'
expect_not_contains INIT_PROJECT_A

echo
echo '===== 7. safe-path defaults and replacement semantics ====='
run_case show-default-paths "$PROJECT_A" \
    -q -nx -batch \
    -ex 'show auto-load safe-path' \
    -ex 'show auto-load scripts-directory'
expect_rc 0
expect_contains '$debugdir:$datadir/auto-load'

run_case set-safe-path-replaces-default "$PROJECT_A" \
    -q -nx -batch \
    -iex "set auto-load safe-path $LAB/safe-empty" \
    -ex 'show auto-load safe-path'
expect_rc 0
expect_contains "$LAB/safe-empty"
expect_not_contains '$debugdir:$datadir/auto-load'

echo
echo '===== 8. objfile gdb script needs both script directory and safe path ====='
OBJ_REL=${BIN#/}
mkdir -p "$AUTO_DIR/$(dirname "$OBJ_REL")"
cp "$FIXTURES/objfile-script.gdb" "$AUTO_DIR/$OBJ_REL-gdb.gdb"

run_case objfile-not-in-scripts-directory "$PROJECT_A" \
    -q -nx -batch \
    -iex 'set debuginfod enabled off' \
    -iex "add-auto-load-safe-path $LAB" \
    -iex 'set debug auto-load on' \
    "$BIN" \
    -ex 'printf "OBJFILE_DONE\n"'
expect_rc 0
expect_markers OBJFILE_DONE
expect_contains 'set auto-load scripts-directory'
expect_not_contains AUTO_OBJFILE_LOADED

run_case objfile-found-but-unsafe "$PROJECT_A" \
    -q -nx -batch \
    -iex 'set debuginfod enabled off' \
    -iex "set auto-load scripts-directory $AUTO_DIR" \
    -iex 'set debug auto-load on' \
    "$BIN" \
    -ex 'printf "OBJFILE_DONE\n"'
expect_rc 0
expect_markers OBJFILE_DONE
expect_contains 'exists.'
expect_contains 'auto-loading has been declined'
expect_not_contains AUTO_OBJFILE_LOADED

run_case objfile-safe-and-searched "$PROJECT_A" \
    -q -nx -batch \
    -iex 'set debuginfod enabled off' \
    -iex "set auto-load scripts-directory $AUTO_DIR" \
    -iex "add-auto-load-safe-path $LAB" \
    -iex 'set debug auto-load on' \
    "$BIN" \
    -ex 'printf "OBJFILE_DONE\n"'
expect_rc 0
expect_markers AUTO_OBJFILE_LOADED OBJFILE_DONE
expect_contains 'matches directory'

run_case objfile-gdb-scripts-off "$PROJECT_A" \
    -q -nx -batch \
    -iex 'set debuginfod enabled off' \
    -iex "set auto-load scripts-directory $AUTO_DIR" \
    -iex "add-auto-load-safe-path $LAB" \
    -iex 'set auto-load gdb-scripts off' \
    "$BIN" \
    -ex 'printf "OBJFILE_DONE\n"'
expect_rc 0
expect_markers OBJFILE_DONE
expect_not_contains AUTO_OBJFILE_LOADED

date -u '+UTC_TIME_END=%Y-%m-%dT%H:%M:%SZ'
if [[ "$FAILURES" -ne 0 ]]; then
    echo "GDBINIT_EXPERIMENT_FAILED assertions=$FAILURES"
    exit 1
fi
echo 'ALL_GDBINIT_ASSERTIONS_PASSED'
