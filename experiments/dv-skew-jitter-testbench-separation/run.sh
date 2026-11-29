#!/usr/bin/env bash
set -euo pipefail

SIM=${1:-build/dv_skew_jitter.vvp}
LOG=results/run1.log
: > "$LOG"

for scenario in 0 1 2 3 4; do
  cmd="vvp $SIM +SCENARIO=$scenario"
  printf '$ %s\n' "$cmd" | tee -a "$LOG"
  set +e
  vvp "$SIM" "+SCENARIO=$scenario" 2>&1 | tee -a "$LOG"
  rc=${PIPESTATUS[0]}
  set -e
  printf 'SCENARIO_EXIT_CODE=%d scenario=%d\n' "$rc" "$scenario" | tee -a "$LOG"
  if [[ $rc -ne 0 ]]; then
    exit "$rc"
  fi
done

printf 'NORMAL_SUITE_PASS scenarios=5\n' | tee -a "$LOG"
