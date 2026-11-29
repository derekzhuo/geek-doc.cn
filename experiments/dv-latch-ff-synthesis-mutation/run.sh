#!/usr/bin/env bash
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT"
mkdir -p build results

fail() {
    printf 'RUN_FAIL %s\n' "$*" >&2
    exit 1
}

run_capture() {
    local log=$1
    shift
    set +e
    "$@" >"$log" 2>&1
    local rc=$?
    while IFS= read -r line; do printf '%s\n' "$line"; done <"$log"
    printf 'TOOL_EXIT log=%s code=%d\n' "$log" "$rc"
    return "$rc"
}

cell_count() {
    local log=$1
    local cell=$2
    awk -v cell="$cell" '$1 == cell { value=$2 } END { print value+0 }' "$log"
}

assert_cell() {
    local log=$1
    local cell=$2
    local expected=$3
    local actual
    actual=$(cell_count "$log" "$cell")
    printf 'CELL_ASSERT log=%s cell=%s expected=%s actual=%s\n' "$log" "$cell" "$expected" "$actual"
    test "$actual" = "$expected" || fail "$log $cell expected $expected actual $actual"
}

assert_marker() {
    local log=$1
    local marker=$2
    grep -Fq "$marker" "$log" || fail "$log missing marker: $marker"
    printf 'MARKER_ASSERT log=%s marker=%s\n' "$log" "$marker"
}

synth() {
    local top=$1
    local log="results/${top}.yosys.log"
    run_capture "$log" yosys -p "read_verilog storage_variants.v; hierarchy -check -top $top; proc; check; stat" ||
        fail "Yosys failed for $top"
    assert_marker "$log" "End of script."
}

simulate() {
    local name=$1
    local define=$2
    local compile_log="results/${name}.compile.log"
    local run_log="results/${name}.sim.log"
    local expected_rc=$3
    local marker=$4
    if test -n "$define"; then
        run_capture "$compile_log" iverilog -g2012 -Wall "$define" -s tb_storage_variants \
            -o "build/${name}.vvp" storage_variants.v tb_storage_variants.sv ||
            fail "iverilog failed for $name"
    else
        run_capture "$compile_log" iverilog -g2012 -Wall -s tb_storage_variants \
            -o "build/${name}.vvp" storage_variants.v tb_storage_variants.sv ||
            fail "iverilog failed for $name"
    fi
    set +e
    run_capture "$run_log" vvp "build/${name}.vvp"
    local rc=$?
    set -e
    test "$rc" = "$expected_rc" || fail "$name vvp expected $expected_rc actual $rc"
    assert_marker "$run_log" "$marker"
    assert_marker "$run_log" "checks=8"
    diff -u "expected/${name}.sim.log" "$run_log" || fail "$name simulation log differs from reviewed baseline"
    printf 'SIM_ASSERT name=%s expected_exit=%s actual_exit=%s\n' "$name" "$expected_rc" "$rc"
}

printf 'COMMAND bash run.sh\n'
printf 'VERSION iverilog=%s\n' "$(iverilog -V 2>&1 | awk 'NR==1 {print; exit}')"
printf 'VERSION yosys=%s\n' "$(yosys -V)"

synth comb_complete
assert_cell results/comb_complete.yosys.log '$dlatch' 0
assert_cell results/comb_complete.yosys.log '$dff' 0

synth latch_level
assert_marker results/latch_level.yosys.log 'Latch inferred for signal'
assert_cell results/latch_level.yosys.log '$dlatch' 1
assert_cell results/latch_level.yosys.log '$dff' 0

synth ff_posedge
assert_cell results/ff_posedge.yosys.log '$dlatch' 0
assert_cell results/ff_posedge.yosys.log '$dff' 1

simulate normal '' 0 TEST_PASS

synth latch_bad_posedge
assert_cell results/latch_bad_posedge.yosys.log '$dlatch' 0
assert_cell results/latch_bad_posedge.yosys.log '$dff' 1
simulate fault -DFAULT_LATCH_SENS 1 TEST_FAIL
assert_marker results/fault.sim.log 'name=transparent_change'
assert_marker results/fault.sim.log 'verdict=FAIL'

# Recovery uses the same source selection and vectors as the first normal run.
simulate recovery '' 0 TEST_PASS
cmp results/normal.sim.log results/recovery.sim.log || fail 'recovery differs from normal simulation'
synth latch_level
assert_marker results/latch_level.yosys.log 'Latch inferred for signal'
assert_cell results/latch_level.yosys.log '$dlatch' 1
assert_cell results/latch_level.yosys.log '$dff' 0

printf 'RUN_PASS normal_checks=8 fault_exit=1 recovery_checks=8 comb_dlatch=0 latch_dlatch=1 ff_dff=1 fault_dff=1\n'
