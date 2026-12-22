#!/usr/bin/env bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/rbreak-regex"
SCEN="$CTX/scenarios"
BIN_C="$CTX/rbreak_regex_c"
BIN_CPP="$CTX/rbreak_regex_cpp"
SRC_C="src/rbreak_regex.c"
SRC_CPP="src/rbreak_regex.cpp"
CFLAGS=(-g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer)
CXXFLAGS=(-g -O0 -std=c++17 -Wall -Wextra -fno-omit-frame-pointer)
export CC="${CC:-gcc}"
export CXX="${CXX:-g++}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-rbreak-regex.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
gdb --version | head -n 1
"$CC" --version | head -n 1
"$CXX" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release
printf 'CFLAGS=%s\n' "${CFLAGS[*]}"
printf 'CXXFLAGS=%s\n' "${CXXFLAGS[*]}"

rm -rf "$CTX"
mkdir -p "$SCEN"
"$CC" "${CFLAGS[@]}" -o "$BIN_C" "$SRC_C" || {
    printf 'COMPILE_FAILED src=%s\n' "$SRC_C" >&2
    exit 1
}
"$CXX" "${CXXFLAGS[@]}" -o "$BIN_CPP" "$SRC_CPP" || {
    printf 'COMPILE_FAILED src=%s\n' "$SRC_CPP" >&2
    exit 1
}
if [[ ! -x "$BIN_C" || ! -x "$BIN_CPP" ]]; then
    printf 'COMPILE_DID_NOT_PRODUCE_EXECUTABLE\n' >&2
    exit 1
fi

FAILURES=0
CHECKS=0

fail() {
    printf 'ASSERT_FAILED %s\n' "$1"
    FAILURES=$((FAILURES + 1))
}

pass() {
    CHECKS=$((CHECKS + 1))
    printf 'ASSERT_OK %s\n' "$1"
}

assert_contains() {
    local name="$1" pattern="$2"
    if grep -Eq -- "$pattern" "$SCEN/$name.out"; then
        pass "$name contains=$pattern"
    else
        fail "$name missing_regex=$pattern"
    fi
}

assert_fixed() {
    local name="$1" text="$2"
    if grep -Fq -- "$text" "$SCEN/$name.out"; then
        pass "$name fixed=$text"
    else
        fail "$name missing_text=$text"
    fi
}

assert_absent() {
    local name="$1" pattern="$2"
    if grep -Eq -- "$pattern" "$SCEN/$name.out"; then
        fail "$name unexpected_regex=$pattern"
    else
        pass "$name absent=$pattern"
    fi
}

assert_count() {
    local name="$1" pattern="$2" expected="$3" count
    count=$( { grep -Eo -- "$pattern" "$SCEN/$name.out" || true; } | wc -l | tr -d ' ')
    if [[ "$count" -eq "$expected" ]]; then
        pass "$name count=$expected pattern=$pattern"
    else
        fail "$name count expected=$expected actual=$count pattern=$pattern"
    fi
}

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' \
        -ex 'set confirm off' -ex 'set breakpoint pending off' \
        -ex 'set trace-commands on')

run_gdb() {
    local bin="$1" name="$2"
    shift 2
    local out="$SCEN/$name.out"
    local -a gdb_cmd=(gdb)
    if command -v stdbuf >/dev/null 2>&1; then
        gdb_cmd=(stdbuf -o0 -e0 gdb)
    fi
    printf '\n===== SCENARIO %s =====\n' "$name"
    printf '$ gdb -q -nx -batch %s' "$bin"
    printf ' %q' "$@"
    printf '\n'
    "${gdb_cmd[@]}" -q -nx -batch "$bin" "${COMMON[@]}" "$@" 2>&1 | tee "$out"
    local rc=${PIPESTATUS[0]}
    printf '[gdb_exit=%d]\n' "$rc"
    printf '%s\n' "$rc" > "$SCEN/$name.rc"
    if [[ "$rc" -eq 0 ]]; then
        pass "$name gdb_exit=0"
    else
        fail "$name gdb_exit expected=0 actual=$rc"
    fi
}

printf '\n--- %s ---\n' "$SRC_C"
nl -ba "$SRC_C"
printf '\n--- %s ---\n' "$SRC_CPP"
nl -ba "$SRC_CPP"

printf '\n--- nm defined symbols: %s ---\n' "$SRC_C"
nm --defined-only "$BIN_C" | grep -E ' [Tt] (cache_|recache_|prefetch_|sensor_|network_|domain_|main)' || true
printf '\n--- nm defined symbols: %s ---\n' "$SRC_CPP"
nm --defined-only "$BIN_CPP" | grep -E ' [TW] ' | grep -E 'compute|Worker|helper|main' || true

EMPTY_BP='No breakpoints, watchpoints, tracepoints, or catchpoints.'
EXITED='\[Inferior 1 \(process [0-9]+\) exited normally\]'
C_TOTAL='RBREAK_C_TOTAL=284'
CPP_TOTAL='RBREAK_CPP_TOTAL=2882'

# 1. unanchored regex on C: cache_ also catches two decoys and a static function
run_gdb "$BIN_C" c_unanchored_cache \
    -ex 'rbreak cache_' \
    -ex 'info breakpoints'

assert_count c_unanchored_cache '^Breakpoint [0-9]+ at ' 8
assert_fixed c_unanchored_cache 'int cache_evict(int);'
assert_fixed c_unanchored_cache 'int cache_fill(int);'
assert_fixed c_unanchored_cache 'int cache_flush(void);'
assert_fixed c_unanchored_cache 'int cache_get(int);'
assert_fixed c_unanchored_cache 'int cache_put(int, int);'
assert_fixed c_unanchored_cache 'static int cache_internal_lookup(int);'
assert_fixed c_unanchored_cache 'int prefetch_cache_reset(int);'
assert_fixed c_unanchored_cache 'int recache_get(int);'
assert_fixed c_unanchored_cache 'in cache_evict at src/rbreak_regex.c:25'
assert_fixed c_unanchored_cache 'in cache_fill at src/rbreak_regex.c:20'
assert_fixed c_unanchored_cache 'in cache_flush at src/rbreak_regex.c:30'
assert_fixed c_unanchored_cache 'in cache_get at src/rbreak_regex.c:10'
assert_fixed c_unanchored_cache 'in cache_put at src/rbreak_regex.c:15'
assert_fixed c_unanchored_cache 'in prefetch_cache_reset at src/rbreak_regex.c:40'
assert_fixed c_unanchored_cache 'in recache_get at src/rbreak_regex.c:35'
assert_fixed c_unanchored_cache 'in cache_internal_lookup at src/rbreak_regex.c:5'
assert_count c_unanchored_cache '^[0-9]+[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 8
assert_absent c_unanchored_cache 'in sensor_read'
assert_absent c_unanchored_cache 'in network_send'

# 2. anchored regex on C: excludes the two decoys, keeps six cache_ functions
run_gdb "$BIN_C" c_anchored_cache \
    -ex 'rbreak ^cache_' \
    -ex 'info breakpoints'

assert_count c_anchored_cache '^Breakpoint [0-9]+ at ' 6
assert_fixed c_anchored_cache 'int cache_get(int);'
assert_fixed c_anchored_cache 'static int cache_internal_lookup(int);'
assert_fixed c_anchored_cache 'in cache_get at src/rbreak_regex.c:10'
assert_fixed c_anchored_cache 'in cache_internal_lookup at src/rbreak_regex.c:5'
assert_count c_anchored_cache '^[0-9]+[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 6
assert_absent c_anchored_cache 'recache_get'
assert_absent c_anchored_cache 'prefetch_cache_reset'
assert_absent c_anchored_cache 'in sensor_read'

# 3. broad main hits domain_report; 4. anchored ^main$ keeps only main
run_gdb "$BIN_C" c_main_broad \
    -ex 'rbreak main' \
    -ex 'info breakpoints'

assert_count c_main_broad '^Breakpoint [0-9]+ at ' 2
assert_fixed c_main_broad 'int domain_report(int);'
assert_fixed c_main_broad 'int main(void);'
assert_fixed c_main_broad 'in domain_report at src/rbreak_regex.c:60'
assert_fixed c_main_broad 'in main at src/rbreak_regex.c:65'
assert_count c_main_broad '^[0-9]+[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 2

run_gdb "$BIN_C" c_main_anchored \
    -ex 'rbreak ^main$' \
    -ex 'info breakpoints'

assert_count c_main_anchored '^Breakpoint [0-9]+ at ' 1
assert_fixed c_main_anchored 'int main(void);'
assert_fixed c_main_anchored 'in main at src/rbreak_regex.c:65'
assert_count c_main_anchored '^[0-9]+[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 1
assert_absent c_main_anchored 'domain_report'

# 5. dot explosion: all source functions plus runtime and PLT stubs
run_gdb "$BIN_C" c_dot_explosion \
    -ex 'rbreak .' \
    -ex 'info breakpoints'

assert_count c_dot_explosion '^Breakpoint [0-9]+ at ' 22
assert_count c_dot_explosion '^[0-9]+[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 22
assert_count c_dot_explosion '[0-9]+[[:space:]]+breakpoint.* in [a-z_]+ at src/rbreak_regex\.c:' 13
assert_count c_dot_explosion '[0-9]+[[:space:]]+breakpoint.*<[a-zA-Z_@]+>$' 9
assert_fixed c_dot_explosion 'in cache_get at src/rbreak_regex.c:10'
assert_fixed c_dot_explosion 'in main at src/rbreak_regex.c:65'
assert_fixed c_dot_explosion '<printf@plt>'
assert_fixed c_dot_explosion '<__cxa_finalize@plt>'
assert_fixed c_dot_explosion '<_init>'
assert_fixed c_dot_explosion '<_start>'
assert_fixed c_dot_explosion '<_fini>'
assert_fixed c_dot_explosion '<deregister_tm_clones>'
assert_fixed c_dot_explosion '<register_tm_clones>'
assert_fixed c_dot_explosion '<__do_global_dtors_aux>'
assert_fixed c_dot_explosion '<frame_dummy>'

# 6. file:regex limits scope; unknown file prefix is silent and sets nothing
run_gdb "$BIN_C" c_file_prefix \
    -ex 'rbreak rbreak_regex.c:^cache_' \
    -ex 'info breakpoints' \
    -ex 'delete breakpoints' \
    -ex 'rbreak missing_file.c:cache_' \
    -ex 'info breakpoints'

assert_count c_file_prefix '^Breakpoint [0-9]+ at ' 6
assert_fixed c_file_prefix 'in cache_get at src/rbreak_regex.c:10'
assert_fixed c_file_prefix 'static int cache_internal_lookup(int);'
assert_count c_file_prefix '^[0-9]+[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 6
assert_fixed c_file_prefix '+rbreak missing_file.c:cache_'
assert_count c_file_prefix 'No breakpoints, watchpoints, tracepoints, or catchpoints.' 1
assert_absent c_file_prefix 'recache_get'
assert_absent c_file_prefix 'prefetch_cache_reset'

# 7. open paren on C matches nothing: C symbol names have no parameter list
run_gdb "$BIN_C" c_open_paren_zero \
    -ex 'rbreak (' \
    -ex 'info breakpoints' \
    -ex 'run'

assert_count c_open_paren_zero '^Breakpoint [0-9]+ at ' 0
assert_count c_open_paren_zero 'No breakpoints, watchpoints, tracepoints, or catchpoints.' 1
assert_fixed c_open_paren_zero '+rbreak ('
assert_fixed c_open_paren_zero "$C_TOTAL"
assert_contains c_open_paren_zero "$EXITED"
assert_absent c_open_paren_zero 'Invalid regexp'

# 8. broken regexp reports an error but batch session still exits 0
run_gdb "$BIN_C" c_invalid_regex \
    -ex 'rbreak [' \
    -ex 'rbreak no_such_symbol_xyz' \
    -ex 'info breakpoints'

assert_fixed c_invalid_regex 'Invalid regexp: Unmatched [ or [^'
assert_count c_invalid_regex 'Invalid regexp' 1
assert_fixed c_invalid_regex '+rbreak ['
assert_fixed c_invalid_regex '+rbreak no_such_symbol_xyz'
assert_count c_invalid_regex '^Breakpoint [0-9]+ at ' 0
assert_count c_invalid_regex 'No breakpoints, watchpoints, tracepoints, or catchpoints.' 1

# 9. no match is silent, leaves the table empty and does not disturb execution
run_gdb "$BIN_C" c_no_match_negative \
    -ex 'rbreak no_such_symbol_xyz' \
    -ex 'info breakpoints' \
    -ex 'run'

assert_count c_no_match_negative '^Breakpoint [0-9]+ at ' 0
assert_count c_no_match_negative 'No breakpoints, watchpoints, tracepoints, or catchpoints.' 1
assert_fixed c_no_match_negative '+rbreak no_such_symbol_xyz'
assert_fixed c_no_match_negative "$C_TOTAL"
assert_contains c_no_match_negative "$EXITED"
assert_absent c_no_match_negative 'Invalid regexp'

# 10. hit, disable all, continue to completion, delete all
run_gdb "$BIN_C" c_hit_disable_delete \
    -ex 'rbreak ^cache_' \
    -ex 'run' \
    -ex 'p key' \
    -ex 'info breakpoints' \
    -ex 'disable' \
    -ex 'info breakpoints' \
    -ex 'continue' \
    -ex 'delete breakpoints' \
    -ex 'info breakpoints'

assert_count c_hit_disable_delete '^Breakpoint [0-9]+ at ' 6
assert_contains c_hit_disable_delete 'Breakpoint [0-9]+, cache_get \(key=1\) at src/rbreak_regex\.c:10'
assert_fixed c_hit_disable_delete '$1 = 1'
assert_count c_hit_disable_delete 'breakpoint already hit 1 time' 2
assert_absent c_hit_disable_delete 'already hit 2 times'
assert_fixed c_hit_disable_delete '+disable'
assert_count c_hit_disable_delete '^[0-9]+[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+n' 6
assert_fixed c_hit_disable_delete '+continue'
assert_fixed c_hit_disable_delete "$C_TOTAL"
assert_contains c_hit_disable_delete "$EXITED"
assert_fixed c_hit_disable_delete '+delete breakpoints'
assert_count c_hit_disable_delete 'No breakpoints, watchpoints, tracepoints, or catchpoints.' 1

# 11. C++ unqualified compute matches overloads, namespaces and decoys
run_gdb "$BIN_CPP" cpp_unanchored_compute \
    -ex 'rbreak compute' \
    -ex 'info breakpoints'

assert_count cpp_unanchored_compute '^Breakpoint [0-9]+ at ' 7
assert_count cpp_unanchored_compute '^[0-9]+[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 7
assert_fixed cpp_unanchored_compute 'double alpha::compute(double);'
assert_fixed cpp_unanchored_compute 'int alpha::compute(int);'
assert_fixed cpp_unanchored_compute 'int alpha::detail::compute(int, int);'
assert_fixed cpp_unanchored_compute 'int alpha::detail::compute_plain(int);'
assert_fixed cpp_unanchored_compute 'int beta::compute(int);'
assert_fixed cpp_unanchored_compute 'int precompute_fast(int);'
assert_fixed cpp_unanchored_compute 'int recompute(int);'
assert_fixed cpp_unanchored_compute 'in alpha::compute(double) at src/rbreak_regex.cpp:12'
assert_fixed cpp_unanchored_compute 'in alpha::compute(int) at src/rbreak_regex.cpp:7'
assert_fixed cpp_unanchored_compute 'in alpha::detail::compute(int, int) at src/rbreak_regex.cpp:19'
assert_fixed cpp_unanchored_compute 'in alpha::detail::compute_plain(int) at src/rbreak_regex.cpp:24'
assert_fixed cpp_unanchored_compute 'in beta::compute(int) at src/rbreak_regex.cpp:34'
assert_fixed cpp_unanchored_compute 'in precompute_fast(int) at src/rbreak_regex.cpp:68'
assert_fixed cpp_unanchored_compute 'in recompute(int) at src/rbreak_regex.cpp:63'
assert_absent cpp_unanchored_compute 'beta::helper'
assert_absent cpp_unanchored_compute 'Worker::'

# 12. namespace prefix
run_gdb "$BIN_CPP" cpp_namespace_prefix \
    -ex 'rbreak ^alpha::' \
    -ex 'info breakpoints'

assert_count cpp_namespace_prefix '^Breakpoint [0-9]+ at ' 4
assert_count cpp_namespace_prefix '^[0-9]+[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 4
assert_fixed cpp_namespace_prefix 'double alpha::compute(double);'
assert_fixed cpp_namespace_prefix 'int alpha::compute(int);'
assert_fixed cpp_namespace_prefix 'int alpha::detail::compute(int, int);'
assert_fixed cpp_namespace_prefix 'int alpha::detail::compute_plain(int);'
assert_absent cpp_namespace_prefix 'beta::compute'
assert_absent cpp_namespace_prefix 'precompute_fast'
assert_absent cpp_namespace_prefix 'recompute'
assert_absent cpp_namespace_prefix 'Worker::'

# 13. exact overload regex includes the parameter list
run_gdb "$BIN_CPP" cpp_signature_exact \
    -ex 'rbreak ^alpha::compute(int)$' \
    -ex 'info breakpoints'

assert_count cpp_signature_exact '^Breakpoint [0-9]+ at ' 1
assert_count cpp_signature_exact '^[0-9]+[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 1
assert_fixed cpp_signature_exact 'int alpha::compute(int);'
assert_fixed cpp_signature_exact 'in alpha::compute(int) at src/rbreak_regex.cpp:7'
assert_absent cpp_signature_exact 'alpha::compute(double)'
assert_absent cpp_signature_exact 'Worker::'

# 14. anchors without the parameter list miss C++ symbols
run_gdb "$BIN_CPP" cpp_anchor_gotchas \
    -ex 'rbreak ^alpha::compute$' \
    -ex 'info breakpoints' \
    -ex 'rbreak ^Worker::run$' \
    -ex 'info breakpoints' \
    -ex 'rbreak Worker' \
    -ex 'info breakpoints'

assert_count cpp_anchor_gotchas '^Breakpoint [0-9]+ at ' 3
assert_count cpp_anchor_gotchas 'No breakpoints, watchpoints, tracepoints, or catchpoints.' 2
assert_fixed cpp_anchor_gotchas '+rbreak ^alpha::compute$'
assert_fixed cpp_anchor_gotchas '+rbreak ^Worker::run$'
assert_fixed cpp_anchor_gotchas '+rbreak Worker'
assert_fixed cpp_anchor_gotchas 'int Worker::run(int);'
assert_fixed cpp_anchor_gotchas 'int Worker::run(int, int);'
assert_fixed cpp_anchor_gotchas 'int Worker::stop(int);'
assert_fixed cpp_anchor_gotchas 'in Worker::run(int) at src/rbreak_regex.cpp:47'
assert_fixed cpp_anchor_gotchas 'in Worker::run(int, int) at src/rbreak_regex.cpp:52'
assert_fixed cpp_anchor_gotchas 'in Worker::stop(int) at src/rbreak_regex.cpp:57'
assert_count cpp_anchor_gotchas '^[0-9]+[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 3
assert_absent cpp_anchor_gotchas 'in alpha::'

# 15. a lone literal '(' matches all twelve C++ functions with signatures
run_gdb "$BIN_CPP" cpp_open_paren_all \
    -ex 'rbreak (' \
    -ex 'info breakpoints'

assert_count cpp_open_paren_all '^Breakpoint [0-9]+ at ' 12
assert_count cpp_open_paren_all '^[0-9]+[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 12
assert_fixed cpp_open_paren_all 'in Worker::run(int) at src/rbreak_regex.cpp:47'
assert_fixed cpp_open_paren_all 'in alpha::compute(double) at src/rbreak_regex.cpp:12'
assert_fixed cpp_open_paren_all 'in beta::helper(int) at src/rbreak_regex.cpp:39'
assert_fixed cpp_open_paren_all 'in main() at src/rbreak_regex.cpp:72'
assert_fixed cpp_open_paren_all 'in recompute(int) at src/rbreak_regex.cpp:63'
assert_absent cpp_open_paren_all '<printf@plt>'
assert_absent cpp_open_paren_all 'Invalid regexp'

# 16. mangled names from nm do not match rbreak regex
run_gdb "$BIN_CPP" cpp_mangled_no_match \
    -ex 'rbreak _ZN5alpha' \
    -ex 'info breakpoints' \
    -ex 'rbreak 7computeEi' \
    -ex 'info breakpoints' \
    -ex 'run'

assert_count cpp_mangled_no_match '^Breakpoint [0-9]+ at ' 0
assert_count cpp_mangled_no_match 'No breakpoints, watchpoints, tracepoints, or catchpoints.' 2
assert_fixed cpp_mangled_no_match '+rbreak _ZN5alpha'
assert_fixed cpp_mangled_no_match '+rbreak 7computeEi'
assert_fixed cpp_mangled_no_match "$CPP_TOTAL"
assert_contains cpp_mangled_no_match "$EXITED"
assert_absent cpp_mangled_no_match 'Invalid regexp'

# 17. C++ main is displayed as main(), so ^main$ misses and ^main hits
run_gdb "$BIN_CPP" cpp_main_anchor \
    -ex 'rbreak ^main$' \
    -ex 'info breakpoints' \
    -ex 'rbreak ^main' \
    -ex 'info breakpoints'

assert_count cpp_main_anchor '^Breakpoint [0-9]+ at ' 1
assert_count cpp_main_anchor 'No breakpoints, watchpoints, tracepoints, or catchpoints.' 1
assert_fixed cpp_main_anchor '+rbreak ^main$'
assert_fixed cpp_main_anchor '+rbreak ^main'
assert_fixed cpp_main_anchor 'int main();'
assert_fixed cpp_main_anchor 'in main() at src/rbreak_regex.cpp:72'
assert_count cpp_main_anchor '^[0-9]+[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 1

# 18. C++ file prefix works; unknown file prefix silently sets nothing
run_gdb "$BIN_CPP" cpp_file_prefix \
    -ex 'rbreak rbreak_regex.cpp:^alpha::' \
    -ex 'info breakpoints' \
    -ex 'delete breakpoints' \
    -ex 'rbreak missing_file.cpp:compute' \
    -ex 'info breakpoints'

assert_count cpp_file_prefix '^Breakpoint [0-9]+ at ' 4
assert_fixed cpp_file_prefix 'in alpha::compute(int) at src/rbreak_regex.cpp:7'
assert_fixed cpp_file_prefix 'in alpha::detail::compute_plain(int) at src/rbreak_regex.cpp:24'
assert_count cpp_file_prefix '^[0-9]+[[:space:]]+breakpoint[[:space:]]+keep[[:space:]]+y' 4
assert_fixed cpp_file_prefix '+rbreak missing_file.cpp:compute'
assert_count cpp_file_prefix 'No breakpoints, watchpoints, tracepoints, or catchpoints.' 1
assert_absent cpp_file_prefix 'beta::compute'
assert_absent cpp_file_prefix 'precompute_fast'
assert_absent cpp_file_prefix 'recompute'

# 19. rbreak has no -qualified option in GDB 15.1: parsed as regex, zero matches
run_gdb "$BIN_CPP" cpp_rbreak_qualified_misuse \
    -ex 'rbreak -qualified alpha::compute' \
    -ex 'info breakpoints' \
    -ex 'run'

assert_fixed cpp_rbreak_qualified_misuse '+rbreak -qualified alpha::compute'
assert_count cpp_rbreak_qualified_misuse '^Breakpoint [0-9]+ at ' 0
assert_count cpp_rbreak_qualified_misuse 'No breakpoints, watchpoints, tracepoints, or catchpoints.' 1
assert_fixed cpp_rbreak_qualified_misuse "$CPP_TOTAL"
assert_contains cpp_rbreak_qualified_misuse "$EXITED"
assert_absent cpp_rbreak_qualified_misuse 'Invalid regexp'

# 20. -qualified is a break flag: one breakpoint with two locations
run_gdb "$BIN_CPP" cpp_break_qualified_control \
    -ex 'break -qualified alpha::compute' \
    -ex 'info breakpoints' \
    -ex 'run' \
    -ex 'continue' \
    -ex 'continue'

assert_fixed cpp_break_qualified_control '(2 locations)'
assert_fixed cpp_break_qualified_control '<MULTIPLE>'
assert_fixed cpp_break_qualified_control 'in alpha::compute(int) at src/rbreak_regex.cpp:7'
assert_fixed cpp_break_qualified_control 'in alpha::compute(double) at src/rbreak_regex.cpp:12'
assert_fixed cpp_break_qualified_control 'Breakpoint 1.1, alpha::compute (x=1) at src/rbreak_regex.cpp:7'
assert_fixed cpp_break_qualified_control 'Breakpoint 1.2, alpha::compute (x=1.5) at src/rbreak_regex.cpp:12'
assert_fixed cpp_break_qualified_control "$CPP_TOTAL"
assert_contains cpp_break_qualified_control "$EXITED"
assert_absent cpp_break_qualified_control 'No breakpoints'

date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf '\nALL_RBREAK_REGEX_ASSERTIONS checks=%d failures=%d\n' "$CHECKS" "$FAILURES"
exit "$FAILURES"
