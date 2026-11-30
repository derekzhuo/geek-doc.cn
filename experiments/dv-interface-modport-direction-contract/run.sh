#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

printf 'bash run.sh%s\n' "${1:+ $1}"
iv_full="$(iverilog -V 2>&1)"
printf '%s\n' "${iv_full%%$'\n'*}"
verilator --version
yosys -V

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

fail() {
    printf 'AUDIT_FAIL: %s\n' "$1"
    exit 1
}

print_log() {
    local log="$1"
    local line
    while IFS= read -r line; do printf '%s\n' "$line"; done <"$log"
}

run_iverilog() {
    local top="$1"
    local log="$TMP_DIR/iverilog_${top}.log"
    local rc

    printf '\n=== Icarus %s ===\n' "$top"
    printf '$ iverilog -g2012 -s %s -o %s.vvp link_if.sv endpoints.sv %s.sv\n' "$top" "$top" "$top"
    set +e
    iverilog -g2012 -s "$top" -o "$TMP_DIR/$top.vvp" \
        link_if.sv endpoints.sv "$top.sv" >"$log" 2>&1
    rc=$?
    set -e
    print_log "$log"
    printf '%s iverilog_exit=%s\n' "$top" "$rc"
    grep -Fq 'endpoints.sv:1: syntax error' "$log" || fail "$top lacked the exact Icarus port syntax error"
    grep -Fq 'endpoints.sv:1: Errors in port declarations.' "$log" || fail "$top lacked the Icarus port declaration diagnostic"
    if grep -Fq 'Attempt to drive input-only modport' "$log"; then
        fail "$top unexpectedly changed the established Icarus diagnostic class"
    fi
    [[ "$rc" -eq 10 ]] || fail "$top expected Icarus exit 10, got $rc"
    printf '%s icarus_boundary=ANSI_modport_port_parse_failed\n' "$top"
}

run_verilator() {
    local top="$1"
    local expected_rc="$2"
    local line="${3:-}"
    local signal="${4:-}"
    local log="$TMP_DIR/verilator_${top}.log"
    local rc

    printf '\n=== Verilator %s ===\n' "$top"
    printf '$ verilator --lint-only -Wall -Wno-DECLFILENAME --top-module %s link_if.sv endpoints.sv %s.sv\n' "$top" "$top"
    set +e
    verilator --lint-only -Wall -Wno-DECLFILENAME --top-module "$top" \
        link_if.sv endpoints.sv "$top.sv" >"$log" 2>&1
    rc=$?
    set -e
    print_log "$log"
    printf '%s verilator_exit=%s\n' "$top" "$rc"

    if [[ -n "$line" ]]; then
        grep -Fq "%Error: endpoints.sv:${line}:16: Attempt to drive input-only modport: '${signal}'" "$log" || \
            fail "$top lacked the exact direction error at $line:16"
        grep -Fq "In instance '${top}.u_bad'" "$log" || fail "$top lacked the failing instance path"
        [[ "$(grep -Fc 'Attempt to drive input-only modport:' "$log" || true)" -eq 1 ]] || \
            fail "$top did not contain exactly one direction error"
        grep -Fq '%Error: Exiting due to 1 error(s)' "$log" || fail "$top lacked the single-error summary"
    else
        if grep -Eq '%(Error|Warning)' "$log"; then fail "$top unexpectedly contained a diagnostic"; fi
        grep -Fq 'V e r i l a t i o n' "$log" || fail "$top successful lint lacked a completion report"
    fi
    [[ "$rc" -eq "$expected_rc" ]] || fail "$top expected Verilator exit $expected_rc, got $rc"
}

run_yosys_boundary() {
    local top="$1"
    local log="$TMP_DIR/yosys_${top}.log"
    local rc

    printf '\n=== Yosys boundary %s ===\n' "$top"
    printf '$ yosys -q -p "read_verilog -sv link_if.sv endpoints.sv %s.sv; hierarchy -top %s"\n' "$top" "$top"
    set +e
    yosys -q -p "read_verilog -sv link_if.sv endpoints.sv $top.sv; hierarchy -top $top" >"$log" 2>&1
    rc=$?
    set -e
    print_log "$log"
    printf '%s yosys_exit=%s\n' "$top" "$rc"
    [[ "$rc" -eq 0 ]] || fail "$top expected the recorded Yosys exit 0, got $rc"
    grep -Fq 'implicitly declared' "$log" || fail "$top lacked the Yosys implicit-identifier boundary warning"
    if grep -Fq 'Attempt to drive input-only modport' "$log"; then
        fail "$top unexpectedly acquired a Yosys direction diagnostic"
    fi
    printf '%s yosys_boundary=zero_exit_is_not_direction_validation\n' "$top"
}

run_functional() {
    local top="$1"
    local sim="$2"
    local expected="$3"
    local obj="$TMP_DIR/obj_${top}"
    local build_log="$TMP_DIR/build_${top}.log"
    local run_log="$TMP_DIR/run_${top}.log"
    local rc

    printf '\n=== Functional %s ===\n' "$top"
    printf '$ verilator --cc --exe --build -Wall -Wno-DECLFILENAME --top-module %s --Mdir obj_%s link_if.sv endpoints.sv %s.sv %s\n' "$top" "$top" "$top" "$sim"
    set +e
    verilator --cc --exe --build -Wall -Wno-DECLFILENAME --top-module "$top" \
        --Mdir "$obj" link_if.sv endpoints.sv "$top.sv" "$sim" >"$build_log" 2>&1
    rc=$?
    set -e
    printf '%s build_exit=%s\n' "$top" "$rc"
    if [[ "$rc" -ne 0 ]]; then print_log "$build_log"; fail "$top functional build failed"; fi
    [[ -x "$obj/V$top" ]] || fail "$top build returned zero without an executable"

    printf '$ obj_%s/V%s\n' "$top" "$top"
    set +e
    "$obj/V$top" >"$run_log" 2>&1
    rc=$?
    set -e
    print_log "$run_log"
    printf '%s run_exit=%s\n' "$top" "$rc"
    [[ "$rc" -eq 0 ]] || fail "$top functional run failed"
    grep -Fq "$expected req=1 ready=1" "$run_log" || fail "$top lacked the independent functional reference"
}

if [[ "${1:-}" == "--negative-control" ]]; then
    # Require a known-bad reverse drive to pass only after pinning its exact diagnostic.
    run_verilator top_master_reverse 0 10 ready
    fail "negative control was not detected"
fi

run_iverilog top_legal
run_iverilog top_hier_legal
run_iverilog top_master_reverse
run_iverilog top_slave_reverse

run_verilator top_legal 0
run_verilator top_hier_legal 0
run_verilator top_master_reverse 1 10 ready
run_verilator top_slave_reverse 1 14 req

run_yosys_boundary top_legal
run_yosys_boundary top_master_reverse
run_yosys_boundary top_slave_reverse

run_functional top_legal sim_main_legal.cpp LEGAL_FUNCTION_PASS
run_functional top_hier_legal sim_main_hier.cpp HIER_FUNCTION_PASS

printf '\nPASS: Verilator rejected both exact reverse drives; legal direct and hierarchical cases linted cleanly.\n'
printf 'PASS: independent C++ checks observed req=1 and ready=1 in both legal topologies.\n'
printf 'PASS: Icarus and Yosys support boundaries were checked separately from Verilator direction enforcement.\n'
