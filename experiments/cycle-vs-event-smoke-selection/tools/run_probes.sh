#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILD="$ROOT/build/probes"
RESULTS="$ROOT/results"
mkdir -p "$BUILD" "$RESULTS"

run_iverilog_probe() {
  local name=$1
  local source=$2
  iverilog -g2012 -Wall -o "$BUILD/${name}-iv" "$source"
  vvp "$BUILD/${name}-iv" | tee "$RESULTS/${name}-icarus.log"
}

run_verilator_probe() {
  local name=$1
  local source=$2
  local mode=$3
  local suffix=$4
  local outdir="$BUILD/verilator-${suffix}-${name}"
  mkdir -p "$outdir"
  set +e
  verilator --binary "$mode" -Wno-fatal --Mdir "$outdir" \
    --top-module "${name}" -o "V${name}" "$source" \
    >"$RESULTS/${name}-verilator-${suffix}-build.log" 2>&1
  local build_rc=$?
  if [[ $build_rc -eq 0 ]]; then
    "$outdir/V${name}" >"$RESULTS/${name}-verilator-${suffix}.log" 2>&1
    local run_rc=$?
  else
    run_rc=not-run
  fi
  set -e
  printf 'VERILATOR_PROBE name=%s mode=%s build_rc=%s run_rc=%s\n' \
    "$name" "$mode" "$build_rc" "$run_rc" \
    | tee "$RESULTS/${name}-verilator-${suffix}-status.log"
}

run_iverilog_probe delay_probe "$ROOT/probes/delay_probe.sv"
run_iverilog_probe four_state_probe "$ROOT/probes/four_state_probe.sv"
run_verilator_probe delay_probe "$ROOT/probes/delay_probe.sv" --timing timing
run_verilator_probe four_state_probe "$ROOT/probes/four_state_probe.sv" --timing timing
run_verilator_probe delay_probe "$ROOT/probes/delay_probe.sv" --no-timing no-timing
run_verilator_probe four_state_probe "$ROOT/probes/four_state_probe.sv" --no-timing no-timing
