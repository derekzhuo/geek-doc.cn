#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$ROOT/results"

"$ROOT/build/icarus/pipe_alu_tb" \
  +ENGINE=icarus +VECTORS="$ROOT/vectors/pipe_alu_basic.vec" \
  | tee "$ROOT/results/functional-icarus.log"

"$ROOT/build/verilator/Vpipe_alu_tb" \
  +ENGINE=verilator +VECTORS="$ROOT/vectors/pipe_alu_basic.vec" \
  | tee "$ROOT/results/functional-verilator.log"
