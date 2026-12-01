#!/usr/bin/env bash
# Print the eight scenario logs' key counters plus the correctness check.
# Usage: bash tools/show-matrix.sh <log-directory>
set -euo pipefail
d="${1:?usage: show-matrix.sh <log-directory>}"
cd "$d"
for s in cold nochg comment content; do
  for m in direct preprocessor; do
    echo "== $m / $s =="
    grep -E 'BUILD_SECONDS|Direct:|Preprocessed:|Misses:|SMOKE' "$m-$s.log" | head -8
  done
done
echo
cat correctness-check.log
