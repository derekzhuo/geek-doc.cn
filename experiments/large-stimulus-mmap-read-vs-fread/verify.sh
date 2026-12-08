#!/usr/bin/env bash
# Deterministic structural checks for the mmap/fread stimulus-reading experiment.
# Runs in an isolated temp copy so the committed matrix.tsv snapshot is preserved.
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
lt() { if [ "$3" -lt "$2" ]; then echo "PASS: $1 ($3<$2)"; pass=$((pass + 1));
    else echo "FAIL: $1 expected<[$2] actual=[$3]"; fail=$((fail + 1)); fi; }
field() { awk -F'\t' -v b="$1" -v p="$2" -v c="$3" -v col="$4" 'NR==1{for(i=1;i<=NF;i++)h[$i]=i} $1==b && $2==p && $3==c{print $(h[col])}' "$MATRIX"; }
total_faults() { awk -F'\t' -v b="$1" -v p="$2" -v c="$3" 'NR==1{for(i=1;i<=NF;i++)h[$i]=i} $1==b && $2==p && $3==c{print $(h["minflt"]) + $(h["majflt"])}' "$MATRIX"; }
count_rows() { awk 'NR>1' "$MATRIX" | wc -l | tr -d ' '; }
unique_checksums() { awk -F'\t' -v p="$1" 'NR>1 && $2==p{print $5}' "$MATRIX" | sort -u | wc -l | tr -d ' '; }
is_positive_number() { awk -v v="$1" 'BEGIN{exit !(v ~ /^[0-9]+([.][0-9]+)?$/ && v > 0)}'; }

check "matrix row count" "8" "$(count_rows)"
check "full scan record count" "2097152" "$(field mmap full cold records)"
check "sparse scan record count" "32768" "$(field mmap skip cold records)"
check "all full checksums agree" "1" "$(unique_checksums full)"
check "all sparse checksums agree" "1" "$(unique_checksums skip)"

for cache in cold hot; do
    mmap_full_flt=$(total_faults mmap full "$cache")
    fread_full_flt=$(total_faults fread full "$cache")
    ge "mmap full $cache has page-fault cost" "$((fread_full_flt + 1000))" "$mmap_full_flt"

    mmap_skip_flt=$(total_faults mmap skip "$cache")
    fread_skip_flt=$(total_faults fread skip "$cache")
    ge "mmap sparse $cache still faults on touched pages" "$((fread_skip_flt + 1000))" "$mmap_skip_flt"

    ge "mmap full $cache RSS grows with mapped pages (KiB)" "100000" "$(field mmap full "$cache" rss_delta_kb)"
    lt "fread full $cache RSS stays bounded (KiB)" "20000" "$(field fread full "$cache" rss_delta_kb)"
    ge "mmap sparse $cache RSS reflects one record per page (KiB)" "20000" "$(field mmap skip "$cache" rss_delta_kb)"
    lt "fread sparse $cache RSS stays bounded (KiB)" "20000" "$(field fread skip "$cache" rss_delta_kb)"
done

for row in $(seq 2 9); do
    throughput=$(awk -F'\t' -v r="$row" 'NR==r{print $7}' "$MATRIX")
    if is_positive_number "$throughput"; then
        echo "PASS: row $row throughput positive ($throughput MiB/s)"; pass=$((pass + 1))
    else
        echo "FAIL: row $row throughput not positive ($throughput)"; fail=$((fail + 1))
    fi
    majflt=$(awk -F'\t' -v r="$row" 'NR==r{print $9}' "$MATRIX")
    if [[ "$majflt" =~ ^[0-9]+$ ]]; then
        echo "PASS: row $row majflt is non-negative ($majflt)"; pass=$((pass + 1))
    else
        echo "FAIL: row $row majflt invalid ($majflt)"; fail=$((fail + 1))
    fi
done

echo
echo "checks pass=$pass fail=$fail"
if [ "$fail" -ne 0 ]; then echo "VERIFY FAILED"; exit 1; fi
echo "VERIFY ALL-OK"
