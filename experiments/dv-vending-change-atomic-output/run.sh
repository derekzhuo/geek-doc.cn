#!/usr/bin/env bash
set -u

cd "$(dirname "$0")"
mkdir -p build

iverilog -g2012 -Wall -s tb_vending_machine -o build/normal.vvp \
  vending_machine.sv tb_vending_machine.sv || exit 1
vvp build/normal.vvp > build/normal.log 2>&1
normal_status=$?
cat build/normal.log
printf 'RAW_NORMAL_VVP_EXIT=%d\n' "$normal_status"
if [ "$normal_status" -ne 0 ]; then
  exit 1
fi

iverilog -g2012 -Wall -DBUG_DUPLICATE_VEND -s tb_vending_machine \
  -o build/fault.vvp vending_machine.sv tb_vending_machine.sv || exit 1
vvp build/fault.vvp > build/fault.log 2>&1
fault_status=$?
cat build/fault.log
printf 'RAW_FAULT_VVP_EXIT=%d\n' "$fault_status"

if [ "$fault_status" -ne 1 ]; then
  printf 'EXPECTED_FAULT_CONFIRMED=no reason=raw_exit\n'
  exit 1
fi
if ! grep -Fqx 'TEST_PASS checks=79 errors=0 vend=4 change=4 change_sum=6' build/normal.log; then
  printf 'EXPECTED_FAULT_CONFIRMED=no reason=normal_summary\n'
  exit 1
fi
if ! grep -Fqx 'TEST_FAIL checks=79 errors=5 vend=8 change=4 change_sum=6' build/fault.log; then
  printf 'EXPECTED_FAULT_CONFIRMED=no reason=fault_summary\n'
  exit 1
fi
if ! grep -Fqx 'CHECK cycle=4 field=vend actual=1 expected=0' build/fault.log; then
  printf 'EXPECTED_FAULT_CONFIRMED=no reason=first_duplicate\n'
  exit 1
fi
if ! grep -Fqx 'CHECK name=vend_count actual=8 expected=4' build/fault.log; then
  printf 'EXPECTED_FAULT_CONFIRMED=no reason=vend_total\n'
  exit 1
fi

printf 'EXPECTED_FAULT_CONFIRMED=yes raw_exit=1 checks=79 errors=5 vend=8\n'
exit 0
