#!/usr/bin/env bash
# Deterministic structural checks for the ccache miss/IO experiment.
# Runs in an isolated temp copy so the committed matrix.tsv snapshot is preserved.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp -r "$SRC_DIR/." "$WORK/"
cd "$WORK"
bash run.sh >run-stdout.log 2>run-stderr.log
MATRIX="$WORK/matrix.tsv"
EVIDENCE="$WORK/run-evidence"
if [ ! -d "$EVIDENCE/logs" ] || [ ! -d "$EVIDENCE/samples" ]; then
    echo "FAIL: run-evidence directory missing"; exit 1
fi

pass=0
fail=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1 ($3)"; pass=$((pass + 1));
    else echo "FAIL: $1 expected=[$2] actual=[$3]"; fail=$((fail + 1)); fi; }
ge() { if [ "$3" -ge "$2" ]; then echo "PASS: $1 ($3>=$2)"; pass=$((pass + 1));
    else echo "FAIL: $1 expected>=[$2] actual=[$3]"; fail=$((fail + 1)); fi; }
field() { awk -F'\t' -v s="$1" -v col="$2" 'NR==1{for(i=1;i<=NF;i++)h[$i]=i} $1==s{print $(h[col])}' "$MATRIX"; }
count_rows() { awk 'NR>1' "$MATRIX" | wc -l | tr -d ' '; }
is_uint() { [[ "$1" =~ ^[0-9]+$ ]]; }

check "matrix row count" "5" "$(count_rows)"

for scenario in prefill hot cold changed pressure; do
    check "$scenario cacheable calls" "8" "$(field "$scenario" cacheable)"
    elapsed=$(field "$scenario" elapsed_ms)
    if is_uint "$elapsed" && [ "$elapsed" -gt 0 ]; then
        echo "PASS: $scenario elapsed positive ($elapsed ms)"; pass=$((pass + 1))
    else
        echo "FAIL: $scenario elapsed invalid ($elapsed)"; fail=$((fail + 1))
    fi
    rd=$(field "$scenario" disk_rd_sect_max)
    wr=$(field "$scenario" disk_wr_sect_max)
    if is_uint "$rd"; then echo "PASS: $scenario read sectors non-negative ($rd)"; pass=$((pass + 1));
    else echo "FAIL: $scenario read sectors invalid ($rd)"; fail=$((fail + 1)); fi
    if is_uint "$wr"; then echo "PASS: $scenario write sectors non-negative ($wr)"; pass=$((pass + 1));
    else echo "FAIL: $scenario write sectors invalid ($wr)"; fail=$((fail + 1)); fi
done

check "prefill hits" "0" "$(field prefill hits)"
check "prefill misses" "8" "$(field prefill misses)"
check "hot hits" "8" "$(field hot hits)"
check "hot misses" "0" "$(field hot misses)"
check "cold hits" "0" "$(field cold hits)"
check "cold misses" "8" "$(field cold misses)"
check "changed hits" "7" "$(field changed hits)"
check "changed misses" "1" "$(field changed misses)"
check "pressure hits" "8" "$(field pressure hits)"
check "pressure misses" "0" "$(field pressure misses)"

unique_checksums=$(awk -F'\t' 'NR>1{print $8}' "$MATRIX" | sort -u | wc -l | tr -d ' ')
check "all scenarios build same binary checksum" "1" "$unique_checksums"
checksum=$(field prefill checksum)
if [[ "$checksum" =~ ^[0-9]+$ ]]; then
    echo "PASS: checksum numeric ($checksum)"; pass=$((pass + 1))
else
    echo "FAIL: checksum invalid ($checksum)"; fail=$((fail + 1))
fi

ge "pressure scenario observes block read traffic (sectors/0.1s)" "1" "$(field pressure disk_rd_sect_max)"
check "stats snapshots captured" "5" "$(find "$EVIDENCE/logs" -name '*.stats' | wc -l | tr -d ' ')"
check "diskstats samples captured" "5" "$(find "$EVIDENCE/samples" -name '*.tsv' | wc -l | tr -d ' ')"
check "each sample file has data points" "5" "$(find "$EVIDENCE/samples" -name '*.tsv' -size +0c | wc -l | tr -d ' ')"

if grep -q 'MARK pressure ' run-stderr.log && grep -q "checksum=$checksum" run-stderr.log; then
    echo "PASS: run stderr contains MARK evidence and program checksum"; pass=$((pass + 1))
else
    echo "FAIL: run logs missing expected evidence"; fail=$((fail + 1))
fi

echo
echo "checks pass=$pass fail=$fail"
if [ "$fail" -ne 0 ]; then echo "VERIFY FAILED"; exit 1; fi
echo "VERIFY ALL-OK"
