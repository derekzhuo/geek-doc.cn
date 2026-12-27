#!/usr/bin/env bash
# GDB-031: catch throw / catch catch 捕获 C++ 异常抛出与传播实测脚本
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
LAB="$PWD"
CTX="$LAB/build/catch-throw"
SCEN="$CTX/scenarios"
BIN="$CTX/catch_exception_probe"
SRC="src/catch_exception_probe.cpp"
CXXFLAGS=(-g -O0 -std=c++17 -Wall -Wextra -fno-omit-frame-pointer)
export CXX="${CXX:-g++}"
export DEBUGINFOD_URLS=

printf '$ bash scripts/run-gdb031-catch-throw.sh\n'
date -u '+UTC_START=%Y-%m-%dT%H:%M:%SZ'
uname -m
uname -r
gdb --version | head -n 1
"$CXX" --version | head -n 1
ldd --version | head -n 1
head -n 6 /etc/os-release
printf 'CXX=%s\n' "$CXX"
printf 'CXXFLAGS=%s\n' "${CXXFLAGS[*]}"

rm -rf "$CTX"
mkdir -p "$SCEN"
"$CXX" "${CXXFLAGS[@]}" -o "$BIN" "$SRC" || {
    printf 'COMPILE_FAILED src=%s\n' "$SRC" >&2
    exit 1
}
if [[ ! -x "$BIN" ]]; then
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

# 取某条 +命令 回显后面第一条 $N = ... 的右值
next_value() {
    local name="$1" cmdline="$2"
    awk -v pat="$cmdline" '
        $0 == pat { want = 1; next }
        want && /^\$/ { print $3; exit }
        want && /^\+/ { exit }
    ' "$SCEN/$name.out"
}

assert_equal() {
    local name="$1" label="$2" a="$3" b="$4"
    if [[ -n "$a" && -n "$b" && "$a" == "$b" ]]; then
        pass "$name equal $label=$a"
    else
        fail "$name unequal $label [$a] vs [$b]"
    fi
}

# 断言 fixed 文本 first 首次出现早于 second 首次出现
assert_before() {
    local name="$1" first="$2" second="$3" a b
    a=$(grep -nF -- "$first" "$SCEN/$name.out" | head -n 1 | cut -d: -f1)
    b=$(grep -nF -- "$second" "$SCEN/$name.out" | head -n 1 | cut -d: -f1)
    if [[ -n "$a" && -n "$b" && "$a" -lt "$b" ]]; then
        pass "$name order [$first]<[$second]"
    else
        fail "$name order expected [$first]($a) < [$second]($b)"
    fi
}

COMMON=(-ex 'set pagination off' -ex 'set debuginfod enabled off' \
        -ex 'set confirm off' -ex 'set breakpoint pending off' \
        -ex 'set trace-commands on')

run_gdb() {
    local bin="$1" name="$2" expected_rc="$3"
    shift 3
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
    if [[ "$rc" -eq "$expected_rc" ]]; then
        pass "$name gdb_exit=$rc"
    else
        fail "$name gdb_exit expected=$expected_rc actual=$rc"
    fi
}

printf '\n--- %s ---\n' "$SRC"
nl -ba "$SRC"

EXITED='\[Inferior 1 \(process [0-9]+\) exited normally\]'
LIBSTDCPP='from /lib/x86_64-linux-gnu/libstdc\+\+\.so\.6'

# 1. catch throw 基本现场：停在 __cxa_throw，bt 回溯到 thrower，$_exception 与 $rdi 给出异常对象
run_gdb "$BIN" catch_throw_basic 0 \
    -ex 'catch throw' \
    -ex 'info breakpoints' \
    -ex 'run throw' \
    -ex 'bt' \
    -ex 'p $_exception' \
    -ex 'p $_exception.code' \
    -ex 'p (char*)$_exception.msg' \
    -ex 'p/x $rdi' \
    -ex 'p/x &$_exception' \
    -ex 'p/x $rsi' \
    -ex 'info symbol $rsi' \
    -ex 'info locals' \
    -ex 'frame 1' \
    -ex 'info locals' \
    -ex 'frame 2' \
    -ex 'info locals' \
    -ex 'frame 0' \
    -ex 'continue'

assert_fixed catch_throw_basic 'Catchpoint 1 (throw)'
assert_count catch_throw_basic '^1[[:space:]]+catchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+exception throw$' 1
assert_count catch_throw_basic 'Catchpoint 1 \(exception thrown\)' 1
assert_contains catch_throw_basic "Catchpoint 1 \\(exception thrown\\), 0x[0-9a-f]+ in __cxa_throw \\(\\) $LIBSTDCPP"
assert_contains catch_throw_basic "^#0[[:space:]]+0x[0-9a-f]+ in __cxa_throw \\(\\) $LIBSTDCPP"
assert_contains catch_throw_basic '^#1[[:space:]]+0x[0-9a-f]+ in thrower \(code=42\) at src/catch_exception_probe.cpp:37$'
assert_contains catch_throw_basic '^#2[[:space:]]+0x[0-9a-f]+ in middle \(\) at src/catch_exception_probe.cpp:42$'
assert_contains catch_throw_basic '^#3[[:space:]]+0x[0-9a-f]+ in catcher_outer \(\) at src/catch_exception_probe.cpp:48$'
assert_contains catch_throw_basic '^#4[[:space:]]+0x[0-9a-f]+ in main \(argc=2, argv=0x[0-9a-f]+\) at src/catch_exception_probe.cpp:112$'
assert_fixed catch_throw_basic '$1 = {code = 42, msg = "payload-from-thrower\000\000\000"}'
assert_fixed catch_throw_basic '$2 = 42'
assert_contains catch_throw_basic '^\$3 = 0x[0-9a-f]+ "payload-from-thrower"$'
assert_equal catch_throw_basic 'rdi==&_exception' \
    "$(next_value catch_throw_basic '+p/x $rdi')" \
    "$(next_value catch_throw_basic '+p/x &$_exception')"
assert_contains catch_throw_basic 'typeinfo for Payload in section \.data\.rel\.ro of .*catch_exception_probe'
assert_fixed catch_throw_basic 'No symbol table info available.'
assert_fixed catch_throw_basic 'local_marker = 420'
assert_contains catch_throw_basic '^guard = \{name = 0x[0-9a-f]+ "middle"\}$'
assert_fixed catch_throw_basic 'UNWIND guard middle'
assert_fixed catch_throw_basic 'CAUGHT Payload code=42 msg=payload-from-thrower'
assert_fixed catch_throw_basic 'MAIN_DONE mode=throw'
assert_contains catch_throw_basic "$EXITED"
assert_before catch_throw_basic 'Catchpoint 1 (exception thrown)' 'UNWIND guard middle'
assert_before catch_throw_basic 'UNWIND guard middle' 'CAUGHT Payload code=42'

# 2. catch catch 单独使用：只停在捕获点 __cxa_begin_catch，不在抛点停；栈展开已完成
run_gdb "$BIN" catch_catch_only 0 \
    -ex 'catch catch' \
    -ex 'info breakpoints' \
    -ex 'run throw' \
    -ex 'bt' \
    -ex 'p $_exception' \
    -ex 'p $_exception.code' \
    -ex 'continue'

assert_fixed catch_catch_only 'Catchpoint 1 (catch)'
assert_count catch_catch_only '^1[[:space:]]+catchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+exception catch$' 1
assert_count catch_catch_only 'Catchpoint 1 \(exception caught\)' 1
assert_contains catch_catch_only "Catchpoint 1 \\(exception caught\\), 0x[0-9a-f]+ in __cxa_begin_catch \\(\\) $LIBSTDCPP"
assert_contains catch_catch_only "^#0[[:space:]]+0x[0-9a-f]+ in __cxa_begin_catch \\(\\) $LIBSTDCPP"
assert_contains catch_catch_only '^#1[[:space:]]+0x[0-9a-f]+ in catcher_outer \(\) at src/catch_exception_probe.cpp:49$'
assert_contains catch_catch_only '^#2[[:space:]]+0x[0-9a-f]+ in main \(argc=2, argv=0x[0-9a-f]+\) at src/catch_exception_probe.cpp:112$'
assert_fixed catch_catch_only '$1 = {code = 42, msg = "payload-from-thrower\000\000\000"}'
assert_fixed catch_catch_only '$2 = 42'
assert_absent catch_catch_only 'exception thrown'
assert_absent catch_catch_only '__cxa_throw'
assert_before catch_catch_only 'THROWER about to throw code=42' 'UNWIND guard middle'
assert_before catch_catch_only 'UNWIND guard middle' 'Catchpoint 1 (exception caught)'
assert_fixed catch_catch_only 'CAUGHT Payload code=42 msg=payload-from-thrower'
assert_fixed catch_catch_only 'MAIN_DONE mode=throw'
assert_contains catch_catch_only "$EXITED"

# 3. catch throw 与 catch catch 同时下：抛点先停、栈展开在两个停点之间发生、捕获点后停
run_gdb "$BIN" throw_and_catch_order 0 \
    -ex 'catch throw' \
    -ex 'catch catch' \
    -ex 'info breakpoints' \
    -ex 'run throw' \
    -ex 'bt 3' \
    -ex 'continue' \
    -ex 'bt 3' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_fixed throw_and_catch_order 'Catchpoint 1 (throw)'
assert_fixed throw_and_catch_order 'Catchpoint 2 (catch)'
assert_count throw_and_catch_order '^1[[:space:]]+catchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+exception throw$' 2
assert_count throw_and_catch_order '^2[[:space:]]+catchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+exception catch$' 2
assert_count throw_and_catch_order 'Catchpoint 1 \(exception thrown\)' 1
assert_count throw_and_catch_order 'Catchpoint 2 \(exception caught\)' 1
assert_contains throw_and_catch_order '^#1[[:space:]]+0x[0-9a-f]+ in thrower \(code=42\) at src/catch_exception_probe.cpp:37$'
assert_contains throw_and_catch_order '^#1[[:space:]]+0x[0-9a-f]+ in catcher_outer \(\) at src/catch_exception_probe.cpp:49$'
assert_count throw_and_catch_order 'catchpoint already hit 1 time' 2
assert_before throw_and_catch_order 'Catchpoint 1 (exception thrown)' 'UNWIND guard middle'
assert_before throw_and_catch_order 'UNWIND guard middle' 'Catchpoint 2 (exception caught)'
assert_contains throw_and_catch_order "$EXITED"

# 4. catch throw 带类型过滤：Payload 匹配，info breakpoints 显示 matching: Payload
run_gdb "$BIN" filter_throw_match 0 \
    -ex 'catch throw Payload' \
    -ex 'info breakpoints' \
    -ex 'run throw' \
    -ex 'p $_exception' \
    -ex 'p (char*)$_exception.msg' \
    -ex 'continue'

assert_fixed filter_throw_match 'Catchpoint 1 (throw)'
assert_fixed filter_throw_match 'matching: Payload'
assert_count filter_throw_match 'Catchpoint 1 \(exception thrown\)' 1
assert_fixed filter_throw_match '$1 = {code = 42, msg = "payload-from-thrower\000\000\000"}'
assert_contains filter_throw_match '^\$2 = 0x[0-9a-f]+ "payload-from-thrower"$'
assert_fixed filter_throw_match 'UNWIND guard middle'
assert_fixed filter_throw_match 'CAUGHT Payload code=42 msg=payload-from-thrower'
assert_fixed filter_throw_match 'MAIN_DONE mode=throw'
assert_contains filter_throw_match "$EXITED"

# 5. 阴性对照：过滤类型不匹配（OtherError 对 Payload）时不报错也不停，异常照常被程序处理
run_gdb "$BIN" filter_throw_mismatch 0 \
    -ex 'catch throw OtherError' \
    -ex 'info breakpoints' \
    -ex 'run throw'

assert_fixed filter_throw_mismatch 'Catchpoint 1 (throw)'
assert_fixed filter_throw_mismatch 'matching: OtherError'
assert_absent filter_throw_mismatch 'exception thrown'
assert_absent filter_throw_mismatch 'exception caught'
assert_absent filter_throw_mismatch 'catchpoint already hit'
assert_fixed filter_throw_mismatch 'THROWER about to throw code=42'
assert_fixed filter_throw_mismatch 'UNWIND guard middle'
assert_fixed filter_throw_mismatch 'CAUGHT Payload code=42 msg=payload-from-thrower'
assert_fixed filter_throw_mismatch 'MAIN_DONE mode=throw'
assert_contains filter_throw_mismatch "$EXITED"

# 6. 另一异常类型 OtherError：catch throw 与 catch catch 都带过滤，各停一次，$_exception 为 {id = 7}
run_gdb "$BIN" filter_other_type 0 \
    -ex 'catch throw OtherError' \
    -ex 'catch catch OtherError' \
    -ex 'info breakpoints' \
    -ex 'run other' \
    -ex 'bt 3' \
    -ex 'p $_exception' \
    -ex 'continue' \
    -ex 'bt 3' \
    -ex 'p $_exception' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_fixed filter_other_type 'Catchpoint 1 (throw)'
assert_fixed filter_other_type 'Catchpoint 2 (catch)'
assert_count filter_other_type 'matching: OtherError' 4
assert_count filter_other_type '^1[[:space:]]+catchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+exception throw$' 2
assert_count filter_other_type '^2[[:space:]]+catchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+exception catch$' 2
assert_count filter_other_type 'Catchpoint 1 \(exception thrown\)' 1
assert_count filter_other_type 'Catchpoint 2 \(exception caught\)' 1
assert_contains filter_other_type '^#1[[:space:]]+0x[0-9a-f]+ in throw_other \(\) at src/catch_exception_probe.cpp:58$'
assert_contains filter_other_type '^#2[[:space:]]+0x[0-9a-f]+ in catch_other \(\) at src/catch_exception_probe.cpp:63$'
assert_contains filter_other_type '^#1[[:space:]]+0x[0-9a-f]+ in catch_other \(\) at src/catch_exception_probe.cpp:64$'
assert_contains filter_other_type '^#2[[:space:]]+0x[0-9a-f]+ in main \(argc=2, argv=0x[0-9a-f]+\) at src/catch_exception_probe.cpp:114$'
assert_fixed filter_other_type '$1 = {id = 7}'
assert_fixed filter_other_type '$2 = {id = 7}'
assert_count filter_other_type 'catchpoint already hit 1 time' 2
assert_fixed filter_other_type 'CAUGHT OtherError id=7'
assert_fixed filter_other_type 'MAIN_DONE mode=other'
assert_contains filter_other_type "$EXITED"

# 7. catch rethrow：内层 catch → throw; 重抛 → 外层 catch；catch throw 只在首次抛出停一次
run_gdb "$BIN" rethrow_chain 0 \
    -ex 'catch throw' \
    -ex 'catch rethrow' \
    -ex 'catch catch' \
    -ex 'info breakpoints' \
    -ex 'run rethrow' \
    -ex 'bt 3' \
    -ex 'continue' \
    -ex 'bt 3' \
    -ex 'continue' \
    -ex 'bt 3' \
    -ex 'p $_exception' \
    -ex 'p $_exception.code' \
    -ex 'continue' \
    -ex 'bt 3' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_fixed rethrow_chain 'Catchpoint 1 (throw)'
assert_fixed rethrow_chain 'Catchpoint 2 (rethrow)'
assert_fixed rethrow_chain 'Catchpoint 3 (catch)'
assert_count rethrow_chain '^1[[:space:]]+catchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+exception throw$' 2
assert_count rethrow_chain '^2[[:space:]]+catchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+exception rethrow$' 2
assert_count rethrow_chain '^3[[:space:]]+catchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+exception catch$' 2
assert_count rethrow_chain 'Catchpoint 1 \(exception thrown\)' 1
assert_count rethrow_chain 'Catchpoint 2 \(exception rethrown\)' 1
assert_count rethrow_chain 'Catchpoint 3 \(exception caught\)' 2
assert_contains rethrow_chain "Catchpoint 2 \\(exception rethrown\\), 0x[0-9a-f]+ in __cxa_rethrow \\(\\) $LIBSTDCPP"
assert_contains rethrow_chain '^#1[[:space:]]+0x[0-9a-f]+ in rethrow_chain \(\) at src/catch_exception_probe.cpp:74$'
assert_contains rethrow_chain '^#1[[:space:]]+0x[0-9a-f]+ in rethrow_chain \(\) at src/catch_exception_probe.cpp:75$'
assert_contains rethrow_chain '^#1[[:space:]]+0x[0-9a-f]+ in rethrow_chain \(\) at src/catch_exception_probe.cpp:78$'
assert_contains rethrow_chain '^#1[[:space:]]+0x[0-9a-f]+ in rethrow_chain \(\) at src/catch_exception_probe.cpp:80$'
assert_fixed rethrow_chain 'INNER_CAUGHT code=9 msg=from-rethrow-inner'
assert_fixed rethrow_chain 'UNWIND guard rethrow-inner'
assert_fixed rethrow_chain 'OUTER_CAUGHT code=9 msg=from-rethrow-inner'
assert_fixed rethrow_chain '$1 = {code = 9, msg = "from-rethrow-inner\000\000\000\000\000"}'
assert_fixed rethrow_chain '$2 = 9'
assert_count rethrow_chain 'catchpoint already hit 1 time' 2
assert_count rethrow_chain 'catchpoint already hit 2 times' 1
assert_before rethrow_chain 'Catchpoint 3 (exception caught)' 'INNER_CAUGHT code=9'
assert_before rethrow_chain 'INNER_CAUGHT code=9' 'Catchpoint 2 (exception rethrown)'
assert_before rethrow_chain 'Catchpoint 2 (exception rethrown)' 'UNWIND guard rethrow-inner'
assert_before rethrow_chain 'UNWIND guard rethrow-inner' 'rethrow_chain () at src/catch_exception_probe.cpp:80'
assert_fixed rethrow_chain 'MAIN_DONE mode=rethrow'
assert_contains rethrow_chain "$EXITED"

# 8. 循环三次抛同类型异常：catch throw 命中 3 次，异常对象地址被复用
run_gdb "$BIN" loop_throws 0 \
    -ex 'catch throw' \
    -ex 'info breakpoints' \
    -ex 'run loop' \
    -ex 'p $_exception.code' \
    -ex 'p/x $rdi' \
    -ex 'continue' \
    -ex 'p $_exception.code' \
    -ex 'p/x $rdi' \
    -ex 'continue' \
    -ex 'p $_exception.code' \
    -ex 'p/x $rdi' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_fixed loop_throws 'Catchpoint 1 (throw)'
assert_count loop_throws 'Catchpoint 1 \(exception thrown\)' 3
assert_fixed loop_throws '$1 = 0'
assert_fixed loop_throws '$3 = 11'
assert_fixed loop_throws '$5 = 22'
assert_fixed loop_throws 'catchpoint already hit 3 times'
assert_fixed loop_throws 'LOOP_CAUGHT i=0 code=0 msg=loop'
assert_fixed loop_throws 'LOOP_CAUGHT i=1 code=11 msg=loop'
assert_fixed loop_throws 'LOOP_CAUGHT i=2 code=22 msg=loop'
loop_addrs=$(grep -E '^\$[0-9]+ = 0x[0-9a-f]+$' "$SCEN/loop_throws.out" | awk '{print $3}')
loop_addr_total=$(printf '%s\n' "$loop_addrs" | grep -c '^0x' || true)
loop_addr_unique=$(printf '%s\n' "$loop_addrs" | grep '^0x' | sort -u | wc -l | tr -d ' ')
if [[ "$loop_addr_total" -eq 3 && "$loop_addr_unique" -eq 1 ]]; then
    pass "loop_throws rdi addresses 3 occurrences 1 unique"
else
    fail "loop_throws rdi addresses total=$loop_addr_total unique=$loop_addr_unique"
fi
assert_fixed loop_throws 'MAIN_DONE mode=loop'
assert_contains loop_throws "$EXITED"

# 9. 阴性对照：无异常路径下 catch throw / catch catch 一次也不触发
run_gdb "$BIN" quiet_no_exception 0 \
    -ex 'catch throw' \
    -ex 'catch catch' \
    -ex 'run quiet' \
    -ex 'info breakpoints'

assert_fixed quiet_no_exception 'Catchpoint 1 (throw)'
assert_fixed quiet_no_exception 'Catchpoint 2 (catch)'
assert_count quiet_no_exception '^[12][[:space:]]+catchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+exception (throw|catch)$' 2
assert_absent quiet_no_exception 'exception thrown'
assert_absent quiet_no_exception 'exception caught'
assert_absent quiet_no_exception 'catchpoint already hit'
assert_fixed quiet_no_exception 'QUIET no exception here'
assert_fixed quiet_no_exception 'MAIN_DONE mode=quiet'
assert_contains quiet_no_exception "$EXITED"

# 10. noexcept 抛出：catch throw 仍命中，但继续后走 std::terminate；
#     catch catch 在 __cxa_call_terminate 内部两次命中，程序最终仍被 SIGABRT 终止
run_gdb "$BIN" noexcept_terminate 0 \
    -ex 'catch throw' \
    -ex 'catch catch' \
    -ex 'run noexcept' \
    -ex 'bt 3' \
    -ex 'p $_exception' \
    -ex 'continue' \
    -ex 'bt 6' \
    -ex 'continue' \
    -ex 'bt 3' \
    -ex 'continue' \
    -ex 'bt 8' \
    -ex 'continue'

assert_count noexcept_terminate 'Catchpoint 1 \(exception thrown\)' 1
assert_count noexcept_terminate 'Catchpoint 2 \(exception caught\)' 2
assert_contains noexcept_terminate '^#1[[:space:]]+0x[0-9a-f]+ in must_not_throw \(\) at src/catch_exception_probe.cpp:101$'
assert_contains noexcept_terminate '^\$1 = \{code = 7, msg = "from-noexcept'
assert_contains noexcept_terminate "^#1[[:space:]]+0x[0-9a-f]+ in __cxa_call_terminate \\(\\) $LIBSTDCPP"
assert_contains noexcept_terminate "^#2[[:space:]]+0x[0-9a-f]+ in __gxx_personality_v0 \\(\\) $LIBSTDCPP"
assert_contains noexcept_terminate '#4[[:space:]]+0x[0-9a-f]+ in _Unwind_RaiseException \(\) from /lib/x86_64-linux-gnu/libgcc_s\.so\.1'
assert_contains noexcept_terminate '^#5[[:space:]]+0x[0-9a-f]+ in __cxa_throw '
assert_fixed noexcept_terminate "terminate called after throwing an instance of 'Payload'"
assert_contains noexcept_terminate 'Program received signal SIGABRT, Aborted\.'
assert_contains noexcept_terminate '^#1[[:space:]]+0x[0-9a-f]+ in raise \(\) from /lib/x86_64-linux-gnu/libc\.so\.6$'
assert_contains noexcept_terminate '^#2[[:space:]]+0x[0-9a-f]+ in abort \(\) from /lib/x86_64-linux-gnu/libc\.so\.6$'
assert_fixed noexcept_terminate 'Program terminated with signal SIGABRT, Aborted.'
assert_fixed noexcept_terminate 'The program no longer exists.'
assert_absent noexcept_terminate 'MAIN_DONE'
assert_absent noexcept_terminate 'exited normally'
assert_absent noexcept_terminate 'CAUGHT '
assert_before noexcept_terminate '__cxa_call_terminate' "terminate called after throwing an instance of 'Payload'"
assert_before noexcept_terminate "terminate called after throwing an instance of 'Payload'" 'Program received signal SIGABRT, Aborted.'
assert_before noexcept_terminate 'Program received signal SIGABRT, Aborted.' 'Program terminated with signal SIGABRT, Aborted.'

# 11. 错误用法与过时命令：info catch 已不存在；未定义的 catch 子命令；多余词被并入正则导致静默不匹配
run_gdb "$BIN" bad_arguments_and_info_catch 0 \
    -ex 'break catcher_outer' \
    -ex 'run throw' \
    -ex 'info catch' \
    -ex 'info exceptions' \
    -ex 'catch nosuch' \
    -ex 'catch throw Payload extra' \
    -ex 'info breakpoints' \
    -ex 'continue'

assert_fixed bad_arguments_and_info_catch 'Undefined info command: "catch".  Try "help info".'
assert_fixed bad_arguments_and_info_catch 'All defined Ada exceptions:'
assert_fixed bad_arguments_and_info_catch 'Undefined catch command: "nosuch".  Try "help catch".'
assert_fixed bad_arguments_and_info_catch 'Catchpoint 2 (throw)'
assert_fixed bad_arguments_and_info_catch 'matching: Payload extra'
assert_count bad_arguments_and_info_catch '^2[[:space:]]+catchpoint[[:space:]]+keep[[:space:]]+y[[:space:]]+exception throw$' 1
assert_absent bad_arguments_and_info_catch 'exception thrown'
assert_fixed bad_arguments_and_info_catch 'CAUGHT Payload code=42 msg=payload-from-thrower'
assert_fixed bad_arguments_and_info_catch 'MAIN_DONE mode=throw'
assert_contains bad_arguments_and_info_catch "$EXITED"

date -u '+UTC_END=%Y-%m-%dT%H:%M:%SZ'
printf '\nALL_CATCH_THROW_ASSERTIONS checks=%d failures=%d\n' "$CHECKS" "$FAILURES"
exit "$FAILURES"
