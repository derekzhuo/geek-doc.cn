#!/usr/bin/env bash
# Deterministic checks for the structured-scoreboard-log replay experiment.
# Runs in an isolated temp copy so the committed matrix.tsv snapshot is preserved.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp -r "$SRC_DIR/." "$WORK/"
cd "$WORK"
bash run.sh >run-stdout.log 2>run-stderr.log
MATRIX="$WORK/matrix.tsv"
EVID="$WORK/run-evidence"

pass=0
fail=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1 ($3)"; pass=$((pass + 1));
    else echo "FAIL: $1 expected=[$2] actual=[$3]"; fail=$((fail + 1)); fi; }
field() { awk -F'\t' -v s="$1" -v f="$2" -v fmt="$3" \
    'NR==1{for(i=1;i<=NF;i++)h[$i]=i} $1==s && $2==fmt{print $(h[f])}' "$MATRIX"; }

check "matrix row count (3 seeds x 2 formats)" "6" "$(awk 'NR>1' "$MATRIX" | wc -l | tr -d ' ')"

for seed in 7 123 2026; do
    check "seed $seed text errors" "1" "$(field "$seed" errors text)"
    check "seed $seed json errors" "1" "$(field "$seed" errors json)"
    check "seed $seed free-text lacks locating fields" "0" "$(field "$seed" has_context text)"
    check "seed $seed json carries locating fields" "1" "$(field "$seed" has_context json)"
    check "seed $seed replay checks one transaction" "1" "$(field "$seed" replay_checked json)"
    check "seed $seed replay reproduces identical mismatch" "1" "$(field "$seed" replay_match json)"

    got=$(field "$seed" got json)
    exp=$(field "$seed" expected json)
    # The injected fault flips exactly the lowest bit: got XOR expected must be 1,
    # which appears as +1 or -1 depending on that bit's original value.
    if [ "$((got ^ exp))" -eq 1 ]; then
        echo "PASS: seed $seed fault flips exactly one bit ($exp -> $got)"; pass=$((pass + 1))
    else
        echo "FAIL: seed $seed got/expected differ by more than one bit ($got vs $exp)"; fail=$((fail + 1))
    fi

    # Independent file-level confirmation that free text cannot be machine-parsed.
    if grep -qE 'seed|txn_id|cycle' "$EVID/logs/seed${seed}-text.log"; then
        echo "FAIL: seed $seed text log unexpectedly contains locating fields"; fail=$((fail + 1))
    else
        echo "PASS: seed $seed text log has no seed/txn_id/cycle"; pass=$((pass + 1))
    fi
    grep -q "REC rebuilt_command=.*--seed $seed --single-txn 42 --fault 42" "$EVID/logs/seed${seed}-rec.txt" \
        && { echo "PASS: seed $seed rebuilt replay command recorded"; pass=$((pass + 1)); } \
        || { echo "FAIL: seed $seed rebuilt command missing/wrong"; fail=$((fail + 1)); }
done

# Different seeds must yield different failing values (no hard-coded constant).
gots=$(awk -F'\t' '$2=="json"{print $6}' "$MATRIX" | sort -u | wc -l | tr -d ' ')
check "three seeds produce three distinct got values" "3" "$gots"

# Full run covers 200 transactions; replay covers exactly one.
check "full run checked count" "200" "$(grep -m1 '"event":"end"' "$EVID/logs/seed7-json.log" | sed -n 's/.*"checked":\([0-9]*\).*/\1/p')"
check "replay checked count" "1" "$(grep -m1 '"event":"end"' "$EVID/logs/seed7-replay.log" | sed -n 's/.*"checked":\([0-9]*\).*/\1/p')"

# Negative case: clean log has no mismatch and produces no replay output.
check "no-fault run errors" "0" "$(grep -c '"event":"mismatch"' "$EVID/logs/nofault-json.log" || true)"
grep -q "NO_MISMATCH" "$EVID/logs/nofault-rec.txt" \
    && { echo "PASS: clean log declines replay with NO_MISMATCH"; pass=$((pass + 1)); } \
    || { echo "FAIL: NO_MISMATCH marker absent"; fail=$((fail + 1)); }
[ ! -e "$EVID/nofault-replay.log" ] \
    && { echo "PASS: no replay output created from clean log"; pass=$((pass + 1)); } \
    || { echo "FAIL: replay output leaked from clean log"; fail=$((fail + 1)); }

# Determinism.
grep -q 'MARK determinism structured_log_byte_identical=yes' run-stderr.log \
    && { echo "PASS: repeated structured run is byte-identical"; pass=$((pass + 1)); } \
    || { echo "FAIL: determinism marker missing"; fail=$((fail + 1)); }

# Three MARK lines, one per seed, all reporting a reproduced mismatch.
check "per-seed MARK count" "3" "$(grep -c 'match=1' run-stderr.log)"

echo
echo "checks pass=$pass fail=$fail"
if [ "$fail" -ne 0 ]; then echo "VERIFY FAILED"; exit 1; fi
echo "VERIFY ALL-OK"
