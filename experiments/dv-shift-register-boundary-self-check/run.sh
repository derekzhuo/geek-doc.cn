#!/usr/bin/env bash
set -u -o pipefail

cd "$(dirname "$0")"
mkdir -p build results
exec > >(tee results/run1.log) 2>&1

failures=0

for n in 1 2 4; do
  echo "+ iverilog -g2012 -Wall -Ptb_shift_register.N=$n -s tb_shift_register -o build/normal-N$n.vvp shift_register.sv tb_shift_register.sv"
  iverilog -g2012 -Wall -Ptb_shift_register.N="$n" -s tb_shift_register -o "build/normal-N$n.vvp" shift_register.sv tb_shift_register.sv || exit 1
  echo "+ vvp build/normal-N$n.vvp"
  vvp "build/normal-N$n.vvp" | tee "results/normal-N$n.log"
  status=${PIPESTATUS[0]}
  if [ "$status" -ne 0 ]; then
    echo "UNEXPECTED_NORMAL_FAILURE N=$n status=$status"
    failures=$((failures + 1))
  else
    case "$n" in
      1) expected_summary='TEST_SUMMARY N=1 cycles=18 checks=37 errors=0' ;;
      2) expected_summary='TEST_SUMMARY N=2 cycles=24 checks=73 errors=0' ;;
      4) expected_summary='TEST_SUMMARY N=4 cycles=36 checks=181 errors=0' ;;
    esac
    if grep -Fqx "$expected_summary" "results/normal-N$n.log" && grep -Fqx "TEST_PASS N=$n" "results/normal-N$n.log"; then
      echo "NORMAL_EXPECTED_PASS N=$n status=0"
    else
      echo "UNEXPECTED_NORMAL_DIAGNOSTIC N=$n"
      failures=$((failures + 1))
    fi
  fi
done

# The first-two-stage source swap needs at least two stages; N=1 is normal-only.
for n in 2 4; do
  echo "+ iverilog -g2012 -Wall -DBUG_SWAP_FIRST_TWO -Ptb_shift_register.N=$n -s tb_shift_register -o build/fault-N$n.vvp shift_register.sv tb_shift_register.sv"
  iverilog -g2012 -Wall -DBUG_SWAP_FIRST_TWO -Ptb_shift_register.N="$n" -s tb_shift_register -o "build/fault-N$n.vvp" shift_register.sv tb_shift_register.sv || exit 1
  echo "+ vvp build/fault-N$n.vvp"
  vvp "build/fault-N$n.vvp" | tee "results/fault-N$n.log"
  status=${PIPESTATUS[0]}
  if [ "$status" -eq 0 ]; then
    echo "FAULT_NOT_DETECTED N=$n status=0"
    failures=$((failures + 1))
  else
    case "$n" in
      2) expected_summary='TEST_SUMMARY N=2 cycles=24 checks=73 errors=15' ;;
      4) expected_summary='TEST_SUMMARY N=4 cycles=36 checks=181 errors=27' ;;
    esac
    if grep -Fqx "$expected_summary" "results/fault-N$n.log" && grep -Fqx "TEST_FAIL N=$n" "results/fault-N$n.log"; then
      echo "FAULT_EXPECTED_FAIL N=$n raw_vvp_status=$status"
    else
      echo "FAULT_FAILED_WITHOUT_SELFCHECK N=$n status=$status"
      failures=$((failures + 1))
    fi
  fi
done

if [ "$failures" -eq 0 ]; then
  echo "REGRESSION_PASS normal_N=1,2,4 fault_expected_fail_N=2,4"
  exit 0
fi

echo "REGRESSION_FAIL unexpected_results=$failures"
exit 1
