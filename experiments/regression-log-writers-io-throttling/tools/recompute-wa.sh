#!/usr/bin/env bash
# 从每组保留的 vmstat 原始日志重算 wa。第三行是开机以来均值，必须跳过；
# 没有间隔样本的组写 NA。只改指定结果目录的 disk.tsv，再重建 summary.tsv。
set -euo pipefail
cd "$(dirname "$0")/.."
RESULT_DIR="${1:-results-v2}"
[[ -f "$RESULT_DIR/disk.tsv" ]] || { echo "missing $RESULT_DIR/disk.tsv" >&2; exit 2; }
[[ -d "$RESULT_DIR" ]] || exit 2

TMP="$RESULT_DIR/disk.tsv.tmp"
trap 'rm -f "$TMP"' EXIT
head -1 "$RESULT_DIR/disk.tsv" > "$TMP"
while IFS=$'\t' read -r round mode lines workers disk_writes sectors disk_ms old_wa; do
    [[ "$round" == "round" ]] && continue
    log="$RESULT_DIR/vmstat-${mode}-${lines}-w${workers}-r${round}.log"
    if [[ ! -f "$log" ]]; then
        echo "missing vmstat log: $log" >&2
        exit 2
    fi
    wa=$(awk 'NR>3 {sum+=$16; n++} END {printf (n?"%.2f":"NA"), (n?sum/n:0)}' "$log")
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$round" "$mode" "$lines" "$workers" "$disk_writes" "$sectors" "$disk_ms" "$wa" >> "$TMP"
done < "$RESULT_DIR/disk.tsv"
mv "$TMP" "$RESULT_DIR/disk.tsv"
trap - EXIT
bash tools/aggregate.sh "$RESULT_DIR"
