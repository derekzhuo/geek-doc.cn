#!/usr/bin/env bash
# Deterministic structural checks for the VCD time-window experiment.
# Runs in an isolated temp copy so the committed matrix.tsv snapshot is preserved.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp -r "$SRC_DIR/." "$WORK/"
cd "$WORK"
bash run.sh >run-stdout.log 2>run-stderr.log
MATRIX="$WORK/matrix.tsv"

pass=0
fail=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1 ($3)"; pass=$((pass + 1));
    else echo "FAIL: $1 expected=[$2] actual=[$3]"; fail=$((fail + 1)); fi; }
lt() { if [ "$3" -lt "$2" ]; then echo "PASS: $1 ($3<$2)"; pass=$((pass + 1));
    else echo "FAIL: $1 expected<[$2] actual=[$3]"; fail=$((fail + 1)); fi; }
is_uint() { [[ "$1" =~ ^[0-9]+$ ]]; }
field() { awk -F'\t' -v m="$1" -v col="$2" 'NR==1{for(i=1;i<=NF;i++)h[$i]=i} $1==m{print $(h[col])}' "$MATRIX"; }

check "matrix row count" "5" "$(awk 'NR>1' "$MATRIX" | wc -l | tr -d ' ')"

for mode in full fixed trigger-on trigger-early trigger-late; do
    bytes=$(field "$mode" vcd_bytes)
    if is_uint "$bytes" && [ "$bytes" -gt 0 ]; then
        echo "PASS: $mode VCD non-empty ($bytes bytes)"; pass=$((pass + 1))
    else
        echo "FAIL: $mode VCD size invalid ($bytes)"; fail=$((fail + 1))
    fi
    check "$mode simulation detects injected fault" "1" "$(field "$mode" fail_detected)"
    first=$(field "$mode" first_ts)
    last=$(field "$mode" last_ts)
    if is_uint "$first" && is_uint "$last" && [ "$last" -gt "$first" ]; then
        echo "PASS: $mode VCD time range sane ($first..$last)"; pass=$((pass + 1))
    else
        echo "FAIL: $mode VCD time range invalid ($first..$last)"; fail=$((fail + 1))
    fi
    elapsed=$(field "$mode" elapsed_ms)
    if is_uint "$elapsed" && [ "$elapsed" -gt 0 ]; then
        echo "PASS: $mode elapsed positive ($elapsed ms)"; pass=$((pass + 1))
    else
        echo "FAIL: $mode elapsed invalid ($elapsed)"; fail=$((fail + 1))
    fi
done

check "full dump covers fault timestamp" "1" "$(field full covers_fail)"
check "fixed window covers fault timestamp" "1" "$(field fixed covers_fail)"
check "on-time trigger covers fault timestamp" "1" "$(field trigger-on covers_fail)"
check "early trigger misses fault timestamp" "0" "$(field trigger-early covers_fail)"
check "late trigger misses fault timestamp" "0" "$(field trigger-late covers_fail)"

full_bytes=$(field full vcd_bytes)
lt "fixed window smaller than full dump" "$full_bytes" "$(field fixed vcd_bytes)"
lt "on-time trigger smaller than full dump" "$full_bytes" "$(field trigger-on vcd_bytes)"
lt "early trigger smaller than full dump" "$full_bytes" "$(field trigger-early vcd_bytes)"
lt "late trigger smaller than full dump" "$full_bytes" "$(field trigger-late vcd_bytes)"

# $dumpon writes current state without a time marker; the first marker is the next
# clock transition 1.5 cycles later (15000ps), e.g. cycle 1800 -> 18015000ps.
check "fixed window first marker follows cycle 1800" "18015000" "$(field fixed first_ts)"
check "on-time trigger first marker follows cycle 1900" "19015000" "$(field trigger-on first_ts)"
check "early trigger first marker follows cycle 1000" "10015000" "$(field trigger-early first_ts)"
check "late trigger first marker follows cycle 2100" "21015000" "$(field trigger-late first_ts)"
check "full dump starts at time zero" "0" "$(field full first_ts)"

check "all five runs detect exactly one fault" "5" "$(grep -c 'MARK fail_detected=1' run-stderr.log)"
if grep -q 'MARK determinism full_vcd_body_identical=yes' run-stderr.log; then
    echo "PASS: repeated full run produces identical VCD body (date header stripped)"; pass=$((pass + 1))
else
    echo "FAIL: determinism marker missing"; fail=$((fail + 1))
fi
if [ "$(cut -f8 "$MATRIX" | tail -n +2 | sort -u | wc -l | tr -d ' ')" = "5" ]; then
    echo "PASS: five VCD snapshots have distinct hashes"; pass=$((pass + 1))
else
    echo "FAIL: VCD hashes not all distinct"; fail=$((fail + 1))
fi

echo
echo "checks pass=$pass fail=$fail"
if [ "$fail" -ne 0 ]; then echo "VERIFY FAILED"; exit 1; fi
echo "VERIFY ALL-OK"
