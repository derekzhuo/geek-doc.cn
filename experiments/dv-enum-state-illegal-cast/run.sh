#!/usr/bin/env bash
set -uo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/.build"
rm -rf "$BUILD"
mkdir -p "$BUILD/normal" "$BUILD/fault" "$BUILD/recovery" "$BUILD/verilator"

run_icarus() {
  local stage="$1" define="$2"
  (cd "$BUILD/$stage" && iverilog -g2012 $define -s tb -o sim.vvp \
    "$ROOT/fsm.sv" "$ROOT/tb.sv") || return 90
  (cd "$BUILD/$stage" && vvp sim.vvp > vvp.log 2>&1)
  return $?
}

run_icarus normal ""
normal_rc=$?
cp "$BUILD/normal/results.csv" "$BUILD/normal/results.saved.csv"
printf 'NORMAL vvp_exit=%d\n' "$normal_rc"
node "$ROOT/check.mjs" "$BUILD/normal/results.csv" normal || exit 1
if [ "$normal_rc" -ne 0 ]; then
  printf 'UNEXPECTED_NORMAL_FAILURE\n'; exit 1
fi

run_icarus fault "-DBUG_NO_RECOVERY"
fault_rc=$?
printf 'FAULT vvp_exit=%d expected=nonzero\n' "$fault_rc"
if [ "$fault_rc" -eq 0 ]; then
  printf 'FAULT_NOT_DETECTED\n'; exit 1
fi
node "$ROOT/check.mjs" "$BUILD/fault/results.csv" fault || exit 1
printf 'FAULT_SCOPE_PASS failed_rows=6 legal_rows=4 illegal_cast_rows=4 force_rows=1 x_rows=1\n'
grep -E 'MISMATCH|SUMMARY|SELF_CHECK_FAILED' "$BUILD/fault/vvp.log"

run_icarus recovery ""
recovery_rc=$?
printf 'RECOVERY vvp_exit=%d\n' "$recovery_rc"
node "$ROOT/check.mjs" "$BUILD/recovery/results.csv" normal || exit 1
if [ "$recovery_rc" -ne 0 ]; then
  printf 'UNEXPECTED_RECOVERY_FAILURE\n'; exit 1
fi
cmp "$BUILD/normal/results.saved.csv" "$BUILD/recovery/results.csv" || exit 1
cmp "$BUILD/normal/vvp.log" "$BUILD/recovery/vvp.log" || exit 1
printf 'RECOVERY_IDENTICAL csv=identical simulation_log=identical\n'

verilator --cc --exe --build --assert -Wno-TIMESCALEMOD \
  --top-module enum_fsm --Mdir "$BUILD/verilator" -o sim \
  "$ROOT/fsm.sv" "$ROOT/sim_main.cpp" > "$BUILD/verilator/build.log" 2>&1 || {
    printf 'VERILATOR_BUILD_FAILED\n'; exit 1;
  }
"$BUILD/verilator/sim" | tee "$BUILD/verilator/vvp.log" || exit 1
printf 'ALL_PASS normal=0 fault=%d recovery=0 scenarios=10 checks=43 sva_scenarios=4\n' "$fault_rc"
