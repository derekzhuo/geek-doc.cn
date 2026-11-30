#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p results
RUN_LOG="${RUN_LOG:-results/run1.log}"
exec > >(tee "$RUN_LOG") 2>&1

run_ok() {
    local label="$1"
    local log="$2"
    shift 2
    local status
    echo "RUN_BEGIN label=$label"
    if "$@" >"$log" 2>&1; then
        status=0
    else
        status=$?
    fi
    echo "TOOL_EXIT label=$label expected=0 actual=$status"
    if [[ "$status" -ne 0 ]]; then
        echo "RUN_FAIL label=$label log=$log"
        exit 1
    fi
}

run_expected_failure() {
    local label="$1"
    local log="$2"
    shift 2
    local status
    echo "RUN_BEGIN label=$label"
    if "$@" >"$log" 2>&1; then
        status=0
    else
        status=$?
    fi
    echo "TOOL_EXIT label=$label expected=1 actual=$status"
    if [[ "$status" -ne 1 ]]; then
        echo "RUN_FAIL label=$label unexpected_status=$status"
        exit 1
    fi
    if ! grep -F "timed_task.v:11: ERROR: syntax error, unexpected '@'" "$log" >/dev/null; then
        echo "RUN_FAIL label=$label missing_exact_diagnostic"
        exit 1
    fi
    echo "EXPECTED_DIAGNOSTIC label=$label text=timed_task.v:11_ERROR_syntax_error unexpected_@"
}

check_line() {
    local text="$1"
    local log="$2"
    if ! grep -F "$text" "$log" >/dev/null; then
        echo "RUN_FAIL missing=$text log=$log"
        exit 1
    fi
    echo "OBSERVED $text"
}

{
    iverilog -V
    yosys -V
    vvp -V
} >results/versions.log 2>&1

run_ok function_compile results/function_compile.log \
    iverilog -g2012 -I . -s tb_comb_function -o results/function.vvp comb_function.v tb_comb_function.sv
run_ok function_rtl_sim results/function_rtl_sim.log vvp results/function.vvp
check_line "FUNCTION_PASS vectors=16 errors=0" results/function_rtl_sim.log
run_ok function_synth results/function_synth.log \
    yosys -p 'read_verilog comb_function.v; hierarchy -check -top comb_function; proc; opt; techmap; opt; stat; write_verilog -noattr results/comb_function_netlist.v'
run_ok function_netlist_compile results/function_netlist_compile.log \
    iverilog -g2012 -I . -s tb_comb_function -o results/function_netlist.vvp results/comb_function_netlist.v tb_comb_function.sv
run_ok function_netlist_sim results/function_netlist_sim.log vvp results/function_netlist.vvp
check_line "FUNCTION_PASS vectors=16 errors=0" results/function_netlist_sim.log

run_ok timed_compile results/timed_compile.log \
    iverilog -g2012 -s tb_timed_task -o results/timed.vvp timed_task.v tb_timed_task.sv
run_ok timed_rtl_sim results/timed_rtl_sim.log vvp results/timed.vvp
check_line "TIMED_TASK_BEFORE time=1000 sum=xx" results/timed_rtl_sim.log
check_line "TIMED_TASK_AFTER time=6000 sum=3" results/timed_rtl_sim.log
run_expected_failure timed_synth results/timed_synth.log \
    yosys -p 'read_verilog timed_task.v; hierarchy -check -top timed_task; proc; opt; stat'

run_ok output_task_compile results/output_task_compile.log \
    iverilog -g2012 -I . -s tb_output_task -o results/output_task.vvp output_task.v tb_output_task.sv
run_ok output_task_rtl_sim results/output_task_rtl_sim.log vvp results/output_task.vvp
check_line "OUTPUT_TASK_PASS vectors=16 errors=0" results/output_task_rtl_sim.log
run_ok output_task_synth results/output_task_synth.log \
    yosys -p 'read_verilog output_task.v; hierarchy -check -top output_task; proc; opt; techmap; opt; stat; write_verilog -noattr results/output_task_netlist.v'
run_ok output_task_netlist_compile results/output_task_netlist_compile.log \
    iverilog -g2012 -I . -s tb_output_task -o results/output_task_netlist.vvp results/output_task_netlist.v tb_output_task.sv
run_ok output_task_netlist_sim results/output_task_netlist_sim.log vvp results/output_task_netlist.vvp
check_line "OUTPUT_TASK_PASS vectors=16 errors=0" results/output_task_netlist_sim.log

# Recovery does not redefine the original failure: compile, simulate and synthesize it again.
run_ok timed_rerun_compile results/timed_rerun_compile.log \
    iverilog -g2012 -s tb_timed_task -o results/timed_rerun.vvp timed_task.v tb_timed_task.sv
run_ok timed_rerun_sim results/timed_rerun_sim.log vvp results/timed_rerun.vvp
check_line "TIMED_TASK_PASS wait=posedge_clk result=3" results/timed_rerun_sim.log
run_expected_failure timed_rerun_synth results/timed_rerun_synth.log \
    yosys -p 'read_verilog timed_task.v; hierarchy -check -top timed_task; proc; opt; stat'

echo "RUN_PASS function_rtl_vectors=16 function_netlist_vectors=16 output_task_rtl_vectors=16 output_task_netlist_vectors=16 timed_sim_passes=2 timed_expected_synthesis_failures=2"
echo "OBSERVED_RUN_EXIT=0"
