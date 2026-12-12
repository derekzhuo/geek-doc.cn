#!/usr/bin/env bash
# 容器内执行：原生文件系统上构建并跑三模式 x 5 轮主测量。
# 每轮是独立进程，峰值 RSS 按进程独立计费；结果落 results/。
set -euo pipefail

cd "$(dirname "$0")"

TXNS=${TXNS:-2000000}
ROUNDS=${ROUNDS:-5}
POOLK=${POOLK:-16}
MODES=${MODES:-"NEW POOL RING"}

mkdir -p results
make clean
make

bash functional.sh

TSV=results/summary.tsv
echo -e "mode\tround\ttxns\telapsed_ns\trss_hwm_kb\tctor\treinit\tissues\tgets\tputs\twraps\tmonitored\tsb_checksum\tpin_checksum" > "$TSV"

field() {
    # $1 日志文件 $2 字段名
    sed -n "s/.* $2=\([^ ]*\).*/\1/p" "$1" | head -1
}

for m in $MODES; do
    for r in $(seq 1 "$ROUNDS"); do
        log="results/raw-${m}-${r}.log"
        "./obj/sim/tb_churn" "+MODE=${m}" "+TXNS=${TXNS}" "+POOL=${POOLK}" | tee "$log"
        res=$(grep '^RESULT' "$log")
        met=$(grep '^METRIC' "$log")
        echo "$res" > "$log.tmp"
        echo "$met" >> "$log.tmp"
        mv "$log.tmp" "$log"
        row="${m}\t${r}\t${TXNS}\t"
        for f in elapsed_ns rss_hwm_kb; do
            row="${row}$(field "$log" "$f")\t"
        done
        for f in ctor reinit issues gets puts wraps monitored sb_checksum pin_checksum; do
            row="${row}$(field "$log" "$f")\t"
        done
        echo -e "${row%\\t}" >> "$TSV"
    done
done

bash summarize.sh
