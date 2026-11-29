#!/bin/sh
set -eu

cd "$(dirname "$0")"
mkdir -p results

set +e
make run > results/run1.log 2>&1
run_rc=$?
set -e
printf 'make_run_exit=%s\n' "$run_rc" >> results/run1.log
if [ "$run_rc" -ne 0 ]; then
  cat results/run1.log
  exit "$run_rc"
fi

set +e
make fault > results/fault.log 2>&1
fault_rc=$?
set -e
printf 'make_fault_exit=%s\n' "$fault_rc" >> results/fault.log
cat results/run1.log
cat results/fault.log
exit "$fault_rc"
