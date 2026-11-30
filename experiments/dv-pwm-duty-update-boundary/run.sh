#!/usr/bin/env bash
set -u
mkdir -p build results
printf '%s\n' 'bash run.sh'
node gen_stimulus.mjs
printf '%s\n' 'EXPECTED_MODEL source=independent_node immediate_cycles=11 shadow_cycles=11 samples_per_mode=88'

compile_and_run() {
  local mode="$1"
  local defines="$2"
  iverilog -g2012 -Wall ${defines} -s tb_pwm_update \
    -o "build/${mode}.vvp" pwm_update.sv tb_pwm_update.sv || return 90
  vvp "build/${mode}.vvp" > "results/${mode}.log" 2>&1
  local rc=$?
  while IFS= read -r line; do
    case "${line}" in
      HIGH_MISMATCH*|TEST_*|*FATAL*) printf '%s\n' "${line}" ;;
    esac
  done < "results/${mode}.log"
  return "${rc}"
}

set +e
compile_and_run immediate '-DIMMEDIATE_MODE'
immediate_rc=$?
compile_and_run shadow ''
shadow_rc=$?
compile_and_run fault '-D BUG_SHADOW_BYPASS'
fault_rc=$?
set -e
node verify.mjs "${immediate_rc}" "${shadow_rc}" "${fault_rc}"
