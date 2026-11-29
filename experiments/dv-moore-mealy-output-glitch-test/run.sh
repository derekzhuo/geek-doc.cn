#!/usr/bin/env bash
set -u -o pipefail

cd "$(dirname "$0")"
IVERILOG="${IVERILOG:-iverilog}"
VVP="${VVP:-vvp}"
mkdir -p build logs
trap 'rm -rf build' EXIT

printf 'COMMAND make run\n'
printf 'NORMAL_BUILD\n'
"$IVERILOG" -g2012 -Wall -s tb_moore_mealy -o build/normal.vvp \
  fsm_outputs.sv tb_moore_mealy.sv || exit 1
"$VVP" build/normal.vvp 2>&1 | tee logs/normal.log
normal_rc=${PIPESTATUS[0]}
if [[ $normal_rc -ne 0 ]] || \
   [[ $(grep -Fxc 'TEST_PASS checks=61 errors=0' logs/normal.log) -ne 1 ]] || \
   grep -q 'verdict=FAIL' logs/normal.log; then
  printf 'HARNESS_FAIL normal contract did not match exactly\n'
  exit 1
fi

printf 'FAULT_BUILD\n'
"$IVERILOG" -g2012 -Wall -DBUG_MOORE_FOLLOWS_REQ -s tb_moore_mealy \
  -o build/fault.vvp fsm_outputs.sv tb_moore_mealy.sv || exit 1
"$VVP" build/fault.vvp 2>&1 | tee logs/fault.log
fault_rc=${PIPESTATUS[0]}
printf 'RAW_FAULT_VVP_EXIT=%d\n' "$fault_rc"

if [[ $fault_rc -ne 1 ]] || \
   [[ $(grep -Fxc 'CHECK name=moore_event_1_time_ns actual=16 expected=25 verdict=FAIL' logs/fault.log) -ne 1 ]] || \
   [[ $(grep -Fxc 'CHECK name=moore_event_count actual=10 expected=6 verdict=FAIL' logs/fault.log) -ne 1 ]] || \
   [[ $(grep -Fxc 'CHECK name=moore_off_edge_events actual=10 expected=0 verdict=FAIL' logs/fault.log) -ne 1 ]] || \
   [[ $(grep -Fxc 'TEST_FAIL checks=69 errors=16' logs/fault.log) -ne 1 ]]; then
  printf 'HARNESS_FAIL fault evidence did not match exactly\n'
  exit 1
fi

printf 'EXPECTED_FAULT_CONFIRMED raw_exit=1 checks=69 errors=16\n'
printf 'ALL_SCENARIOS_PASS normal_checks=61 fault_checks=69\n'
