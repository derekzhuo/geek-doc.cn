#!/usr/bin/env bash
set -u -o pipefail

cd "$(dirname "$0")"
rm -rf build
mkdir -p build results
rm -f results/*.log
trap 'rm -rf build' EXIT
failures=0
runs=0

run_tool() {
  local name="$1" expected="$2"
  shift 2
  runs=$((runs + 1))
  "$@" >"results/$name.log" 2>&1
  local actual=$?
  printf 'TOOL_EXIT name=%s expected=%s actual=%s\n' "$name" "$expected" "$actual"
  if [ "$actual" -ne "$expected" ]; then
    failures=$((failures + 1))
  fi
}

require_text() {
  local log="$1" text="$2"
  if grep -F "$text" "$log" >/dev/null 2>&1; then
    printf 'TEXT_ASSERT log=%s text=%s verdict=PASS\n' "$log" "$text"
  else
    printf 'TEXT_ASSERT log=%s text=%s verdict=FAIL\n' "$log" "$text"
    failures=$((failures + 1))
  fi
}

cell_count() {
  local log="$1" cell="$2"
  awk -v cell="$cell" '$1 == cell { value=$2 } END { print value+0 }' "$log"
}

require_cells() {
  local top="$1" expected_dff="$2" expected_dlatch="$3"
  local actual_dff actual_dlatch
  actual_dff=$(cell_count "results/$top.yosys.log" '$dff')
  actual_dlatch=$(cell_count "results/$top.yosys.log" '$dlatch')
  printf 'CELL_ASSERT top=%s dff=%s/%s dlatch=%s/%s\n' \
    "$top" "$actual_dff" "$expected_dff" "$actual_dlatch" "$expected_dlatch"
  if [ "$actual_dff" -ne "$expected_dff" ] || [ "$actual_dlatch" -ne "$expected_dlatch" ]; then
    failures=$((failures + 1))
  fi
}

printf 'VERSION iverilog='
iverilog -V 2>&1 | { IFS= read -r line; printf '%s\n' "$line"; }
printf 'VERSION vvp='
vvp -V 2>&1 | { IFS= read -r line; printf '%s\n' "$line"; }
verilator --version
yosys -V

for top in continuous_wire procedural_comb procedural_ff; do
  run_tool "$top.iverilog" 0 iverilog -g2005 -Wall -s "$top" -o "build/$top.vvp" assignment_matrix.v
  run_tool "$top.verilator" 0 verilator --lint-only --language 1364-2005 -Wall -Wno-DECLFILENAME --top-module "$top" assignment_matrix.v
done

run_tool invalid_reg_continuous.iverilog 1 iverilog -g2005 -Wall -s invalid_reg_continuous -o build/invalid_reg.vvp assignment_matrix.v
require_text results/invalid_reg_continuous.iverilog.log "Variable 'y' cannot be driven by a continuous assignment/module."
run_tool invalid_reg_continuous.verilator 0 verilator --lint-only --language 1364-2005 -Wall -Wno-DECLFILENAME --top-module invalid_reg_continuous assignment_matrix.v

run_tool invalid_wire_procedural.iverilog 1 iverilog -g2005 -Wall -s invalid_wire_procedural -o build/invalid_wire.vvp assignment_matrix.v
require_text results/invalid_wire_procedural.iverilog.log "'y' is not a valid l-value for a procedural assignment."
run_tool invalid_wire_procedural.verilator 1 verilator --lint-only --language 1364-2005 -Wall -Wno-DECLFILENAME --top-module invalid_wire_procedural assignment_matrix.v
require_text results/invalid_wire_procedural.verilator.log '%Error-PROCASSWIRE:'

run_tool multi_wire.iverilog 0 iverilog -g2005 -Wall -s multi_wire -o build/multi_wire.vvp assignment_matrix.v
run_tool multi_wire.verilator 0 verilator --lint-only --language 1364-2005 -Wall -Wno-DECLFILENAME --top-module multi_wire assignment_matrix.v
run_tool multi_reg.iverilog 0 iverilog -g2005 -Wall -s multi_reg -o build/multi_reg.vvp assignment_matrix.v
run_tool multi_reg.verilator 1 verilator --lint-only --language 1364-2005 -Wall -Wno-DECLFILENAME --top-module multi_reg assignment_matrix.v
require_text results/multi_reg.verilator.log '%Warning-MULTIDRIVENPROC:'
require_text results/multi_reg.verilator.log '%Error: Exiting due to 2 warning(s)'

run_tool normal.compile 0 iverilog -g2005 -Wall -s tb_assignment_matrix -o build/normal.vvp assignment_matrix.v tb_assignment_matrix.sv
run_tool normal.sim 0 vvp build/normal.vvp
require_text results/normal.sim.log 'TEST_PASS checks=12 errors=0'

run_tool fault.iverilog 1 iverilog -g2005 -Wall -DFAULT_REG_CONT -s procedural_comb -o build/fault.vvp assignment_matrix.v
require_text results/fault.iverilog.log "Variable 'y' cannot be driven by a continuous assignment/module."
run_tool fault.verilator 0 verilator --lint-only --language 1364-2005 -Wall -Wno-DECLFILENAME -DFAULT_REG_CONT --top-module procedural_comb assignment_matrix.v

run_tool recovered.compile 0 iverilog -g2005 -Wall -s tb_assignment_matrix -o build/recovered.vvp assignment_matrix.v tb_assignment_matrix.sv
run_tool recovered.sim 0 vvp build/recovered.vvp
require_text results/recovered.sim.log 'TEST_PASS checks=12 errors=0'
if diff -u results/normal.sim.log results/recovered.sim.log >results/recovery.diff.log 2>&1; then
  printf 'RECOVERY_ASSERT same_12_checks=PASS\n'
else
  printf 'RECOVERY_ASSERT same_12_checks=FAIL\n'
  failures=$((failures + 1))
fi

run_tool multi_wire_tb.compile 0 iverilog -g2005 -Wall -s tb_multi_wire -o build/multi_wire_tb.vvp assignment_matrix.v tb_multi_wire.sv
run_tool multi_wire_tb.sim 0 vvp build/multi_wire_tb.vvp
require_text results/multi_wire_tb.sim.log 'TEST_PASS checks=4 errors=0'

for top in continuous_wire procedural_comb procedural_ff multi_wire multi_reg; do
  run_tool "$top.yosys" 0 yosys -p "read_verilog assignment_matrix.v; hierarchy -check -top $top; proc; check; stat"
done
require_cells continuous_wire 0 0
require_cells procedural_comb 0 0
require_cells procedural_ff 1 0
require_text results/procedural_comb.yosys.log 'No latch inferred for signal'
require_text results/procedural_comb.yosys.log '     $mux                            1'
require_text results/procedural_ff.yosys.log 'created $dff cell'
require_text results/multi_wire.yosys.log 'Warning: multiple conflicting drivers'
require_text results/multi_reg.yosys.log 'Warning: multiple conflicting drivers'

if [ "$failures" -eq 0 ] && [ "$runs" -eq 27 ]; then
  printf 'RUN_PASS tool_runs=27 behavioral_checks=16 structural_tops=3 fault_captured=1 recovery=identical\n'
  exit 0
fi
printf 'RUN_FAIL tool_runs=%d failed_assertions=%d\n' "$runs" "$failures"
exit 1
