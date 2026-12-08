#!/usr/bin/env bash
# Compare legacy free-text scoreboard errors with structured JSON logs, then
# prove a single-case replay can be rebuilt mechanically from the JSON fields.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
EVID="$SRC_DIR/run-evidence"
trap 'rm -rf "$WORK"' EXIT
rm -rf "$EVID"
mkdir -p "$EVID/logs"

g++ -std=c++17 -O2 -Wall -Wextra -I"$SRC_DIR/src" "$SRC_DIR/src/main.cpp" -o "$WORK/sim"

MATRIX="$SRC_DIR/matrix.tsv"
printf 'seed\tformat\terrors\thas_context\treplay_checked\tgot\texpected\treplay_match\n' >"$MATRIX"

json_field() {  # json_field <line> <key>
    printf '%s' "$1" | sed -n "s/.*\"$2\":\\([0-9]*\\).*/\\1/p"
}
json_hex() {    # json_hex <line> <key>  -> quoted hex value without quotes
    printf '%s' "$1" | sed -n "s/.*\"$2\":\"\\(0x[0-9a-f]*\\)\".*/\\1/p"
}

for seed in 7 123 2026; do
    "$WORK/sim" --seed "$seed" --txns 200 --fault 42 --format text >"$EVID/logs/seed${seed}-text.log"
    "$WORK/sim" --seed "$seed" --txns 200 --fault 42 --format json >"$EVID/logs/seed${seed}-json.log"

    text_err=$(grep -c '^ERROR' "$EVID/logs/seed${seed}-text.log")
    json_line=$(grep -m1 '"event":"mismatch"' "$EVID/logs/seed${seed}-json.log")
    json_err=$(grep -c '"event":"mismatch"' "$EVID/logs/seed${seed}-json.log")
    got=$(json_hex "$json_line" got)
    expected=$(json_hex "$json_line" expected)
    txn=$(json_field "$json_line" txn_id)

    # Free-text carries no seed/cycle/txn id: a field extractor finds nothing.
    if grep -qE 'seed|txn_id|cycle' "$EVID/logs/seed${seed}-text.log"; then text_ctx=1; else text_ctx=0; fi
    json_ctx=1

    # Rebuild and run the single-case replay from the structured log.
    set +e
    bash "$SRC_DIR/replay.sh" "$WORK/sim" "$EVID/logs/seed${seed}-json.log" \
        "$EVID/logs/seed${seed}-replay.log" >"$EVID/logs/seed${seed}-rec.txt" 2>&1
    rc=$?
    set -e
    [ "$rc" -eq 0 ] || { echo "replay failed seed=$seed rc=$rc" >&2; exit 1; }

    replay_line=$(grep -m1 '"event":"mismatch"' "$EVID/logs/seed${seed}-replay.log")
    replay_checked=$(grep -m1 '"event":"end"' "$EVID/logs/seed${seed}-replay.log" | sed -n 's/.*"checked":\([0-9]*\).*/\1/p')
    r_got=$(json_hex "$replay_line" got)
    r_exp=$(json_hex "$replay_line" expected)
    [ "$r_got" = "$got" ] && [ "$r_exp" = "$expected" ] && match=1 || match=0
    [ "$txn" = "42" ] || { echo "unexpected txn id seed=$seed" >&2; exit 1; }

    printf '%s\ttext\t%s\t%s\tNA\t%s\t%s\tNA\n' "$seed" "$text_err" "$text_ctx" "$got" "$expected" >>"$MATRIX"
    printf '%s\tjson\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$seed" "$json_err" "$json_ctx" "$replay_checked" "$got" "$expected" "$match" >>"$MATRIX"
    echo "MARK seed=$seed errors=$json_err txn=$txn got=$got expected=$expected replay_checked=$replay_checked match=$match" >&2
done

# Negative case: no fault injected -> no mismatch -> replay must decline to run.
"$WORK/sim" --seed 7 --txns 200 --fault -1 --format json >"$EVID/logs/nofault-json.log"
nofault_err=$(grep -c '"event":"mismatch"' "$EVID/logs/nofault-json.log" || true)
set +e
bash "$SRC_DIR/replay.sh" "$WORK/sim" "$EVID/logs/nofault-json.log" "$EVID/nofault-replay.log" \
    >"$EVID/logs/nofault-rec.txt" 2>&1
nofault_rc=$?
set -e
[ "$nofault_rc" -eq 3 ] || { echo "expected replay exit 3 on clean log, got $nofault_rc" >&2; exit 1; }
[ ! -e "$EVID/nofault-replay.log" ] || { echo "replay output must not be created on clean log" >&2; exit 1; }
echo "MARK nofault errors=$nofault_err replay_exit=$nofault_rc no_output=1" >&2

# Determinism: same seed must produce a byte-identical structured log.
"$WORK/sim" --seed 7 --txns 200 --fault 42 --format json >"$WORK/det.log"
if cmp -s "$WORK/det.log" "$EVID/logs/seed7-json.log"; then
    echo "MARK determinism structured_log_byte_identical=yes" >&2
else
    echo "MARK determinism structured_log_byte_identical=NO" >&2
    exit 1
fi

echo "wrote $MATRIX"
