#!/usr/bin/env bash
# Rebuild a single-case replay command from a structured (JSON) scoreboard log.
# Usage: replay.sh <sim_binary> <structured_log.json> <replay_output.json>
# Exit: 0 = mismatch found and replay executed; 3 = no mismatch in log (nothing to replay).
set -euo pipefail

sim=$1
log=$2
out=$3

line=$(grep -m1 '"event":"mismatch"' "$log" || true)
if [ -z "$line" ]; then
    echo "NO_MISMATCH no replay command generated"
    exit 3
fi

field() { printf '%s' "$line" | sed -n "s/.*\"$1\":\\([0-9]*\\).*/\\1/p"; }
seed=$(field seed)
txn=$(field txn_id)

if [ -z "$seed" ] || [ -z "$txn" ]; then
    echo "PARSE_FAIL required field missing from structured log" >&2
    exit 4
fi

# The rebuilt command pins the seed and the exact failing transaction, so the
# replay touches one transaction instead of the whole regression stream.
cmd=("$sim" --seed "$seed" --single-txn "$txn" --fault "$txn" --format json)
echo "REC rebuilt_command=$sim --seed $seed --single-txn $txn --fault $txn --format json"
"${cmd[@]}" >"$out"
