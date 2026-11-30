#!/usr/bin/env bash
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
rm -rf build results
mkdir -p build results

RUN_ID="dv-delay-20261201-001"
printf 'RUN_ID=%s\n' "$RUN_ID" > results/run.env
exec > >(tee "$ROOT/results/run1.log") 2>&1

printf 'COMMAND=bash -x ./run.sh\n'
printf 'RUN id=%s stage=regression\n' "$RUN_ID"
printf 'HOST uname=%s\n' "$(uname -a)"

run_cmd() {
    local id="$1"
    shift
    local log="results/${id}.log"
    local rc
    {
        printf 'RUN id=%s command=%s\n' "$RUN_ID" "$id"
        printf 'COMMAND='
        printf '%q ' "$@"
        printf '\n'
        "$@"
        rc=$?
        printf 'RAW id=%s exit=%d\n' "$id" "$rc"
    } > "$log" 2>&1
    cat "$log"
    return "$rc"
}

run_cmd version_iverilog iverilog -V
run_cmd version_vvp vvp -V
run_cmd version_yosys yosys -V
run_cmd version_python python3 --version

run_cmd compile_delay iverilog -g2012 -s tb_compare -o build/tb_delay.vvp src/delay_line.v tb/tb_compare.v
run_cmd sim_delay vvp build/tb_delay.vvp
run_cmd synth_delay yosys -s scripts/synth_delay.ys
run_cmd synth_tb yosys -s scripts/synth_tb.ys

run_cmd compile_counter iverilog -g2012 -DDUT_COUNTER -s tb_compare -o build/tb_counter.vvp src/delay_line.v src/counter_flag.v tb/tb_compare.v
run_cmd sim_counter vvp build/tb_counter.vvp
run_cmd synth_counter yosys -s scripts/synth_counter.ys

SIMLIB="$(yosys-config --datdir)/simlib.v"
printf 'RUN id=%s simlib=%s\n' "$RUN_ID" "$SIMLIB"

run_cmd compile_delay_netlist iverilog -g2012 -DDUT_DELAY_NETLIST -s tb_compare -o build/tb_delay_netlist.vvp "$SIMLIB" src/delay_line.v build/delay_netlist.v tb/tb_compare.v
run_cmd sim_delay_netlist vvp build/tb_delay_netlist.vvp
run_cmd compile_counter_netlist iverilog -g2012 -DDUT_COUNTER_NETLIST -s tb_compare -o build/tb_counter_netlist.vvp "$SIMLIB" src/delay_line.v build/counter_netlist.v tb/tb_compare.v
run_cmd sim_counter_netlist vvp build/tb_counter_netlist.vvp

run_cmd compile_counter_fault iverilog -g2012 -DDUT_COUNTER -DMUTATE_COUNTER -s tb_compare -o build/tb_counter_fault.vvp src/delay_line.v src/counter_flag.v tb/tb_compare.v
run_cmd sim_counter_fault vvp build/tb_counter_fault.vvp
run_cmd sim_counter_recovery vvp build/tb_counter.vvp

python3 scripts/check_results.py --results results --self-test > results/negative_checks.log 2>&1
negative_rc=$?
{
    printf 'RUN id=%s command=negative_checks\n' "$RUN_ID"
    printf 'COMMAND=python3 scripts/check_results.py --results results --self-test\n'
} > results/negative_header.tmp
cat results/negative_header.tmp results/negative_checks.log > results/negative_checks.with_header
mv results/negative_checks.with_header results/negative_checks.log
rm results/negative_header.tmp
printf 'RAW id=negative_checks exit=%d\n' "$negative_rc" >> results/negative_checks.log
cat results/negative_checks.log

run_cmd check_final python3 scripts/check_results.py --results results --require-negative
final_rc=$?
printf 'REGRESSION run_id=%s exit=%d\n' "$RUN_ID" "$final_rc"
exit "$final_rc"
