#!/usr/bin/env bash
# Independent structural checks for the small-file tar metadata experiment.
# Runs in an isolated temp copy so the committed matrix.tsv snapshot is never
# overwritten. Only deterministic invariants are asserted; elapsed times vary
# with host load and are checked for presence/validity, not ordering.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp -r "$SRC_DIR/." "$WORK/"
cd "$WORK"
bash run.sh >run-stdout.log 2>&1
MATRIX="$WORK/matrix.tsv"

pass=0
fail=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1 ($3)"; pass=$((pass + 1));
    else echo "FAIL: $1 expected=[$2] actual=[$3]"; fail=$((fail + 1)); fi; }
ge() { if [ "$3" -ge "$2" ]; then echo "PASS: $1 ($3>=$2)"; pass=$((pass + 1));
    else echo "FAIL: $1 expected>=[$2] actual=[$3]"; fail=$((fail + 1)); fi; }
field() { awk -F'\t' -v r="$1" -v c="$2" 'NR==1{for(i=1;i<=NF;i++)h[$i]=i} $1==r{print $(h[c])}' "$MATRIX"; }

[ -f "$MATRIX" ] || { echo "FATAL: matrix.tsv missing"; exit 1; }
TOTAL=$((16 * 1048576))

# Constant payload: fan-out is the only variable
check "few payload equals 16 MiB" "$TOTAL" "$(field few payload_bytes)"
check "many payload equals 16 MiB" "$TOTAL" "$(field many-plain-tar payload_bytes)"
check "few file count" "16" "$(field few files)"
check "many file count" "4096" "$(field many-plain-tar files)"

# Member counts drive per-header metadata
check "few tar members" "16" "$(field few members)"
check "many tar members" "4096" "$(field many-plain-tar members)"
check "grouped bundle count" "16" "$(field many-grouped-tar files)"
check "grouped tar members" "16" "$(field many-grouped-tar members)"

# Tar header math: 512 B per member is a hard lower bound on overhead
pred=$(field prediction overhead_bytes)
ge "many overhead meets 4096x512 header lower bound" "$pred" "$(field many-plain-tar overhead_bytes)"
ge "many overhead dwarfs few overhead (>=100x)" "$(( $(field few overhead_bytes) * 100 ))" "$(field many-plain-tar overhead_bytes)"

# Grouping collapses the archive back to the few-file size
check "grouped archive size equals few-file archive" "$(field few tar_bytes)" "$(field many-grouped-tar tar_bytes)"
check "grouped overhead equals few overhead" "$(field few overhead_bytes)" "$(field many-grouped-tar overhead_bytes)"

# Functional safety: plain tar round trip preserves every file, copy preserves count
check "plain tar round-trip integrity" "ok" "$(field many-plain-tar integrity)"
copied=$(grep -o 'copied_files=[0-9]*' run-stdout.log | head -1 | cut -d= -f2)
check "recursive copy preserved all files" "4096" "$copied"

# Grouped path must be genuinely reversible: extract bundles, split per the
# manifest sidecar, and independently checksum every reconstructed file.
check "grouped reconstruction integrity" "ok" "$(field many-grouped-tar integrity)"
reconstructed=$(grep -o 'reconstructed=[0-9]*' run-stdout.log | head -1 | cut -d= -f2)
check "grouped reconstruction file count" "4096" "$reconstructed"
if grep -q 'grp_integrity=ok' run-stdout.log; then
    echo "PASS: grouped integrity marker present (grp_integrity=ok)"; pass=$((pass + 1))
else
    echo "FAIL: grouped grp_integrity marker missing"; fail=$((fail + 1))
fi

# Timing fields are populated positive integers (illustration only, not ordered)
for c in copy_ms tar_create_ms tar_extract_ms; do
    v=$(field many-plain-tar "$c")
    if [[ "$v" =~ ^[0-9]+$ ]] && [ "$v" -ge 0 ]; then
        echo "PASS: $c populated ($v)"; pass=$((pass + 1))
    else
        echo "FAIL: $c not a non-negative integer ($v)"; fail=$((fail + 1))
    fi
done

echo
echo "checks pass=$pass fail=$fail"
if [ "$fail" -ne 0 ]; then echo "VERIFY FAILED"; exit 1; fi
echo "VERIFY ALL-OK"
