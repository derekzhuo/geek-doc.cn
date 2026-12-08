#!/usr/bin/env bash
# Sample summed /proc/diskstats sector deltas every 0.1s into $1.
# Standalone script so its background pid is directly killable by run.sh.
set -euo pipefail
out=$1
last_rd=""
last_wr=""
while true; do
    read -r rd wr < <(awk '{ r += $6; w += $10 } END { print r, w }' /proc/diskstats)
    if [[ -n "$last_rd" ]]; then
        echo "$((rd - last_rd)) $((wr - last_wr))" >>"$out"
    fi
    last_rd=$rd
    last_wr=$wr
    sleep 0.1
done
