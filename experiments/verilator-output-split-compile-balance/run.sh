#!/usr/bin/env bash
# output-split sweep on a fixed 128-worker model.
# For every split tier, run three clean rounds: full verilate+build timing,
# generated TU inventory, smoke checksum, then a single-TU incremental build.
set -euo pipefail
cd "$(dirname "$0")"
RESULTS=results
mkdir -p "$RESULTS"

elapsed() { awk -v t0="$1" -v t1="$2" 'BEGIN { printf "%.3f", t1 - t0 }'; }

{
  date -u +%Y-%m-%dT%H:%M:%SZ
  uname -a
  echo "nproc=$(nproc)"
  verilator --version
  g++ --version | head -1
  make --version | head -1
} | tee "$RESULTS/env.log"

TIERS=("default" "4000" "2000" "1000" "500")
ROUNDS=3

: > "$RESULTS/sweep.log"
: > "$RESULTS/incr.log"

for tier in "${TIERS[@]}"; do
  for round in $(seq 1 "$ROUNDS"); do
    make distclean >/dev/null
    if [ "$tier" = "default" ]; then
      split_arg=""
    else
      split_arg="SPLIT=$tier"
    fi

    t0=$(date +%s.%N)
    make $split_arg J="$(nproc)" >/dev/null
    t1=$(date +%s.%N)
    clean_seconds=$(elapsed "$t0" "$t1")

    gen_count=$(ls obj_dir/V*.cpp | wc -l | tr -d ' ')
    max_tu=$(wc -l obj_dir/V*.cpp | sort -n | head -n -1 | tail -1 | awk '{print $1}')
    smoke=$(make smoke | tail -1)
    checksum=$(echo "$smoke" | sed -n 's/.*checksum=\(0x[0-9a-f]*\).*/\1/p')

    echo "TIER=$tier ROUND=$round GEN_CPP=$gen_count MAX_TU_LINES=$max_tu CLEAN_SECONDS=$clean_seconds CHECKSUM=$checksum" \
      | tee -a "$RESULTS/sweep.log"

    t0=$(date +%s.%N)
    make $split_arg incr J="$(nproc)" > "$RESULTS/.incr-last.log" 2>&1
    t1=$(date +%s.%N)
    incr_seconds=$(elapsed "$t0" "$t1")
    incr_target=$(grep -o 'INCR_TARGET=.*' "$RESULTS/.incr-last.log" | head -1)
    echo "TIER=$tier ROUND=$round INCR_SECONDS=$incr_seconds $incr_target" \
      | tee -a "$RESULTS/incr.log"
  done
done
rm -f "$RESULTS/.incr-last.log"

echo "--- checksum uniqueness across tiers (expect exactly one value) ---" | tee -a "$RESULTS/sweep.log"
sort -u <(sed -n 's/.*CHECKSUM=\(0x[0-9a-f]*\).*/\1/p' "$RESULTS/sweep.log") \
  | tee "$RESULTS/checksum-uniq.log"
