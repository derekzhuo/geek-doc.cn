#!/usr/bin/env bash
set -uo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT" || exit 1
mkdir -p .build results

normal() {
  printf '$ ./run.sh normal\n' | tee results/normal.log
  iverilog -g2012 -Wall -s tb_fsm_recovery \
    -o .build/normal.vvp fsm.sv tb_fsm_recovery.sv || return 1
  vvp .build/normal.vvp 2>&1 | tee -a results/normal.log
  local rc=${PIPESTATUS[0]}
  printf 'vvp_normal_exit=%d\n' "$rc" | tee -a results/normal.log
  [[ $rc -eq 0 ]] || return 1
  grep -Fqx 'SUMMARY tests=34 passed=34 failed=0' results/normal.log || return 1
  grep -Fqx 'RESULT PASS' results/normal.log || return 1
  if grep -q '^DIAG ' results/normal.log; then
    return 1
  fi
  printf 'NORMAL_CONFIRMED tests=34 failures=0\n' | tee -a results/normal.log
}

fault() {
  iverilog -g2012 -Wall -DFAULTY_DEFAULT -s tb_fsm_recovery \
    -o .build/fault.vvp fsm.sv tb_fsm_recovery.sv || return 1
  vvp .build/fault.vvp 2>&1 | tee results/fault.log
  local rc=${PIPESTATUS[0]}
  printf 'vvp_fault_exit=%d\n' "$rc" | tee -a results/fault.log
  [[ $rc -eq 1 ]] || return 1
  grep -Fqx 'SUMMARY tests=34 passed=27 failed=7' results/fault.log || return 1
  grep -Fqx 'RESULT FAIL' results/fault.log || return 1
  [[ $(grep -c '^DIAG ' results/fault.log) -eq 7 ]] || return 1
  while IFS= read -r diagnostic; do
    grep -Fqx "$diagnostic" results/fault.log || return 1
  done <<'DIAGNOSTICS'
DIAG encoding=binary kind=illegal expected_state=000 actual_state=011 expected_bd=00 actual_bd=00
DIAG encoding=onehot kind=illegal expected_state=001 actual_state=000 expected_bd=00 actual_bd=00
DIAG encoding=onehot kind=illegal expected_state=001 actual_state=011 expected_bd=00 actual_bd=00
DIAG encoding=onehot kind=illegal expected_state=001 actual_state=101 expected_bd=00 actual_bd=00
DIAG encoding=onehot kind=illegal expected_state=001 actual_state=110 expected_bd=00 actual_bd=00
DIAG encoding=onehot kind=illegal expected_state=001 actual_state=111 expected_bd=00 actual_bd=00
DIAG encoding=gray kind=illegal expected_state=000 actual_state=010 expected_bd=00 actual_bd=00
DIAGNOSTICS
  printf 'EXPECTED_FAULT confirmed_exit=1 tests=34 diagnostics=7\n' | tee -a results/fault.log
}

structural() {
  verilator --lint-only -Wall -Wno-fatal --top-module fsm fsm.sv \
    2>&1 | tee results/structural.log
  local lint_rc=${PIPESTATUS[0]}
  printf 'verilator_lint_exit=%d\n' "$lint_rc" | tee -a results/structural.log
  [[ $lint_rc -eq 0 ]] || return 1
  yosys -p 'read_verilog -sv fsm.sv; hierarchy -top fsm; proc; opt; stat' \
    2>&1 | tee -a results/structural.log
  local stat_rc=${PIPESTATUS[0]}
  printf 'yosys_stat_exit=%d\n' "$stat_rc" | tee -a results/structural.log
  [[ $stat_rc -eq 0 ]] || return 1
}

case "${1:-all}" in
  normal)
    normal
    ;;
  fault)
    fault
    ;;
  structural)
    structural
    ;;
  all)
    rm -rf .build
    mkdir -p .build results
    rm -f results/normal.log results/fault.log results/structural.log results/fsm_recovery.vcd
    normal || exit 1
    fault || exit 1
    structural || exit 1
    printf 'ALL_PASS normal_tests=34 fault_tests=34 fault_diagnostics=7\n'
    ;;
  *)
    printf 'usage: %s [all|normal|fault|structural]\n' "$0" >&2
    exit 2
    ;;
esac
