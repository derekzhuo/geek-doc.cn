#!/usr/bin/env bash
# Four scenarios x two ccache modes, real measurements inside the
# geek-eda:ccache container. All logs land in results/.
set -euo pipefail
cd "$(dirname "$0")"
RESULTS=results
mkdir -p "$RESULTS"

elapsed() { awk -v t0="$1" -v t1="$2" 'BEGIN { printf "%.3f", t1 - t0 }'; }

env_snapshot() {
  {
    ccache --version | head -1
    verilator --version
    g++ --version | head -1
    uname -a
    echo "--- ccache config (key items) ---"
    ccache --print-config 2>/dev/null | grep -E '^(sloppiness|direct_mode|compiler_check|run_second_cpp|base_dir)' || true
  } | tee "$RESULTS/env.log"
}

# One instrumented build: zero ccache stats, rebuild all objects, then dump
# stats, wall time and the smoke checksum.
run_case() {
  local mode=$1 scenario=$2
  export CCACHE_DIR="$PWD/.ccache-$mode"
  if [ "$mode" = direct ]; then
    export CCACHE_DIRECT=true
    unset CCACHE_NODIRECT
  else
    export CCACHE_NODIRECT=true
    unset CCACHE_DIRECT
  fi
  local log="$RESULTS/${mode}-${scenario}.log"
  make clean-obj >/dev/null
  ccache -z >/dev/null
  local t0 t1
  t0=$(date +%s.%N)
  make
  t1=$(date +%s.%N)
  {
    echo "=== mode=$mode scenario=$scenario CCACHE_DIRECT=${CCACHE_DIRECT:-unset} CCACHE_NODIRECT=${CCACHE_NODIRECT:-unset} ==="
    echo "BUILD_SECONDS=$(elapsed "$t0" "$t1")"
    ccache -s
    ./build/vtop_sim
  } 2>&1 | tee "$log"
}

# Timing-only pass: repeat each scenario 3 rounds, record every build time.
timing_pass() {
  local mode=$1
  export CCACHE_DIR="$PWD/.ccache-time-$mode"
  if [ "$mode" = direct ]; then
    export CCACHE_DIRECT=true
    unset CCACHE_NODIRECT
  else
    export CCACHE_NODIRECT=true
    unset CCACHE_DIRECT
  fi
  rm -rf "$CCACHE_DIR"
  bash tools/gen_header.sh base >/dev/null
  local round scenario
  for round in 1 2 3; do
    for scenario in cold nochg comment content; do
      case "$scenario" in
        cold)    rm -rf "$CCACHE_DIR" ;;
        nochg)   ;;
        comment) bash tools/gen_header.sh comment >/dev/null ;;
        content) bash tools/gen_header.sh content >/dev/null ;;
      esac
      make clean-obj >/dev/null
      local t0 t1
      t0=$(date +%s.%N)
      make >/dev/null
      t1=$(date +%s.%N)
      echo "TIMING mode=$mode round=$round scenario=$scenario seconds=$(elapsed "$t0" "$t1")" \
        | tee -a "$RESULTS/timing.log"
    done
    bash tools/gen_header.sh base >/dev/null
  done
}

debug_attribution() {
  # Fresh-cache decision trace for all four direct-mode outcomes.
  bash tools/debug-attribution.sh 2>&1 | tee "$RESULTS/debug-attribution.log"
}

main() {
  env_snapshot
  bash tools/gen_header.sh base
  make verilate

  local mode scenario
  for mode in direct preprocessor; do
    rm -rf ".ccache-$mode"
    export CCACHE_DIR="$PWD/.ccache-$mode"
    for scenario in cold nochg comment content; do
      case "$scenario" in
        cold)    rm -rf "$CCACHE_DIR" ;;
        nochg)   ;;
        comment) bash tools/gen_header.sh comment ;;
        content) bash tools/gen_header.sh content ;;
      esac
      run_case "$mode" "$scenario"
    done
    bash tools/gen_header.sh base >/dev/null
  done

  timing_pass direct
  timing_pass preprocessor

  debug_attribution
  bash tools/gen_header.sh base >/dev/null

  # Correctness: same scenario must give the same checksum under both modes.
  {
    for scenario in cold nochg comment content; do
      d=$(grep -o 'CHECKSUM=0x[0-9a-f]*' "results/direct-${scenario}.log" | tail -1)
      p=$(grep -o 'CHECKSUM=0x[0-9a-f]*' "results/preprocessor-${scenario}.log" | tail -1)
      if [ "$d" = "$p" ]; then
        echo "MATCH scenario=$scenario $d"
      else
        echo "DIFFER scenario=$scenario direct=[$d] preprocessor=[$p]"
      fi
    done
  } | tee "$RESULTS/correctness-check.log"
}

main "$@"
