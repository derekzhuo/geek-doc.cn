#!/usr/bin/env bash
# Print the key rebuild-scope evidence collected under public/shots.
# Used for an interactive review of run1.log and the explain traces.
set -euo pipefail

SHOTS="${1:-$HOME/Project/performance_profile/public/shots/verilator-cmake-header-rebuild-scope}"

echo "== medians, edge counts, content hashes, checksums =="
grep -E "median_ms|edges_per_round|content_changed|checksum|restored" "$SHOTS/run1.log"

echo
echo "== pkg round 5: why both tops are dirty =="
grep -m2 "ninja explain" "$SHOTS/explain-pkg-r5.log"

echo
echo "== mod_a round 5: why only sim_a is dirty =="
grep -m1 "ninja explain" "$SHOTS/explain-mod_a-r5.log"

echo
echo "== comment round 5: mtime-driven rebuild =="
grep -m1 "ninja explain" "$SHOTS/explain-comment-r5.log"
