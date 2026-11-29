#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
rm -rf build
mkdir -p build

printf '%s\n' './run.sh'
printf '%s\n' 'iverilog -g2012 -Wall -s tb_style_equivalence -o build/normal.vvp fsm_one.v fsm_two.v fsm_three.v tb_style_equivalence.v'
iverilog -g2012 -Wall -s tb_style_equivalence -o build/normal.vvp \
  fsm_one.v fsm_two.v fsm_three.v tb_style_equivalence.v
printf '%s\n' 'vvp build/normal.vvp'
set +e
vvp build/normal.vvp 2>&1 | tee build/normal-vvp.log
normal_status=${PIPESTATUS[0]}
set -e
if [ "$normal_status" -ne 0 ]; then
  printf 'ERROR normal vvp exited %d\n' "$normal_status"
  exit 1
fi

printf '%s\n' 'iverilog -g2012 -Wall -DINJECT_MISSING_DEFAULT -s tb_style_equivalence -o build/fault.vvp fsm_one.v fsm_two.v fsm_three_fault.v tb_style_equivalence.v'
iverilog -g2012 -Wall -DINJECT_MISSING_DEFAULT -s tb_style_equivalence -o build/fault.vvp \
  fsm_one.v fsm_two.v fsm_three_fault.v tb_style_equivalence.v
printf '%s\n' 'vvp build/fault.vvp'
set +e
vvp build/fault.vvp 2>&1 | tee build/fault-vvp.log
fault_status=${PIPESTATUS[0]}
set -e
printf 'RAW fault vvp exit=%d (nonzero required)\n' "$fault_status"
if [ "$fault_status" -eq 0 ]; then
  printf '%s\n' 'ERROR injected fault was not rejected by raw vvp'
  exit 1
fi

# Convert the expected fault to a passing regression only when complete,
# exact summaries and the fixed mechanism diagnostic each occur exactly once.
require_exact_line() {
  local expected="$1"
  local file="$2"
  local count
  count=$(grep -Fxc -- "$expected" "$file" || true)
  if [ "$count" -ne 1 ]; then
    printf 'ERROR exact diagnostic count=%d expected=1: %s\n' "$count" "$expected"
    exit 1
  fi
}
require_exact_line 'SUMMARY normal: cycles=24 checks=216 mismatches=0 PASS' build/normal-vvp.log
require_exact_line 'SUMMARY fault-injection: cycles=24 checks=216 mismatches=18 FAIL' build/fault-vvp.log
require_exact_line 'DIAG fault: missing hold default reuses stale DONE next-state value in WAIT' build/fault-vvp.log
printf 'SUMMARY regression: normal=PASS fault_detected=PASS raw_fault_vvp=%d PASS\n' "$fault_status"
