#!/bin/bash
# 逐个运行故意错误的例子；非零退出和指定诊断才是预期结果。
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
mkdir -p build results

probe_failed=0

run_case() {
    local name="$1"
    local pattern="$2"
    shift 2
    local log="results/${name}.log"
    local rc

    {
        printf '[command]'
        printf ' %q' "$@"
        printf '\n'
    } > "$log"

    "$@" >> "$log" 2>&1
    rc=$?
    printf '\n[exit] %s=%s\n' "$name" "$rc" >> "$log"

    if [ "$rc" -eq 0 ]; then
        printf 'FAIL %-22s unexpectedly exited 0 (%s)\n' "$name" "$log"
        probe_failed=1
        return
    fi

    if ! grep -q "$pattern" "$log"; then
        printf 'FAIL %-22s exit=%s but missing pattern: %s\n' "$name" "$rc" "$pattern"
        probe_failed=1
        return
    fi

    printf 'PASS %-22s expected failure exit=%s, matched %s\n' "$name" "$rc" "$pattern"
}

run_case lint_latch "LATCH" \
    verilator --lint-only --Wall --top-module bad_latch bad/bad_latch.v

run_case lint_multidriver "MULTIDRIVEN" \
    verilator --lint-only --Wall --top-module bad_multidriver bad/bad_multidriver.v

run_case lint_blocking "BLKSEQ" \
    verilator --lint-only --Wall --top-module bad_blocking bad/bad_blocking.v

run_case sim_blocking "bad blocking behavior detected" \
    bash -c 'iverilog -g2012 -s bad_blocking_tb -o build/bad_blocking.vvp bad/bad_blocking.v tests/bad_blocking_tb.v && vvp build/bad_blocking.vvp'

run_case sim_width_sign "bad width/sign behavior detected" \
    bash -c 'iverilog -g2012 -s bad_datapath_tb -o build/bad_datapath.vvp bad/bad_adder.v bad/bad_sext.v tests/bad_datapath_tb.v && vvp build/bad_datapath.vvp'

if [ "$probe_failed" -ne 0 ]; then
    printf 'negative probe: FAILED\n'
    exit 1
fi

printf 'negative probe: all five cases produced the expected failure\n'
