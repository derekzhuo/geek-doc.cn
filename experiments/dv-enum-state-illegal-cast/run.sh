#!/usr/bin/env bash
set -uo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/.build"
rm -rf "$BUILD"
mkdir -p "$BUILD/normal" "$BUILD/fault" "$BUILD/recovery" "$BUILD/verilator" "$BUILD/verilator_negative"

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
printf 'FAULT vvp_exit=%d expected=1\n' "$fault_rc"
if [ "$fault_rc" -ne 1 ]; then
  printf 'FAULT_NOT_DETECTED expected=1 actual=%d\n' "$fault_rc"; exit 1
fi
node "$ROOT/check.mjs" "$BUILD/fault/results.csv" fault || exit 1
fault_diagnostics=(
  'MISMATCH check=next_state actual=100 expected=000'
  'MISMATCH check=next_state actual=101 expected=000'
  'MISMATCH check=next_state actual=110 expected=000'
  'MISMATCH check=next_state actual=111 expected=000'
  'MISMATCH check=release_recovered actual=110 expected=000'
  'MISMATCH check=x_recovered actual=xxx expected=000'
  'SUMMARY scenarios=10 checks=60 failures=6'
  'SELF_CHECK_FAILED failures=6'
)
for diagnostic in "${fault_diagnostics[@]}"; do
  if ! grep -F "$diagnostic" "$BUILD/fault/vvp.log" >/dev/null; then
    printf 'FAULT_LOG_FAIL missing=%s\n' "$diagnostic"; exit 1
  fi
done
mismatch_count=$(grep -c '^MISMATCH ' "$BUILD/fault/vvp.log" || true)
if [ "$mismatch_count" -ne 6 ]; then
  printf 'FAULT_LOG_FAIL mismatch_count=%d expected=6\n' "$mismatch_count"; exit 1
fi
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
sva_recovery_count=$(grep -Ec '^VERILATOR_RECOVER raw=[4-7] state=0 busy=0 done=0$' "$BUILD/verilator/vvp.log" || true)
if [ "$sva_recovery_count" -ne 4 ] || ! grep -F 'VERILATOR_SVA_PASS scenarios=4 settled=4' "$BUILD/verilator/vvp.log" >/dev/null; then
  printf 'SVA_SETTLEMENT_FAIL recoveries=%d expected=4\n' "$sva_recovery_count"; exit 1
fi
verilator --cc --exe --build --assert -Wno-TIMESCALEMOD \
  -DBUG_NO_RECOVERY -CFLAGS -DEXPECT_SVA_FAILURE \
  --top-module enum_fsm --Mdir "$BUILD/verilator_negative" -o sim \
  "$ROOT/fsm.sv" "$ROOT/sim_main.cpp" > "$BUILD/verilator_negative/build.log" 2>&1 || {
    printf 'VERILATOR_NEGATIVE_BUILD_FAILED\n'; exit 1;
  }
set +e
"$BUILD/verilator_negative/sim" > "$BUILD/verilator_negative/vvp.log" 2>&1
sva_negative_rc=$?
set -e
cat "$BUILD/verilator_negative/vvp.log"
if [ "$sva_negative_rc" -ne 1 ] || ! grep -F 'SVA_RECOVERY_FAILED' "$BUILD/verilator_negative/vvp.log" >/dev/null; then
  printf 'SVA_NEGATIVE_FAIL exit=%d\n' "$sva_negative_rc"; exit 1
fi
printf 'SVA_NEGATIVE_PASS expected_exit=1 diagnostic=SVA_RECOVERY_FAILED\n'
printf 'ALL_PASS normal=0 fault=%d recovery=0 scenarios=10 checks=60 sva_scenarios=4\n' "$fault_rc"
