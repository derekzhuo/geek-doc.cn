#!/usr/bin/env bash
# 三组（外加一档极端超售）调度对照的公共驱动：
# 同一组 worker、同一份工作量，重复 ROUNDS 轮，记录整组墙钟与每 worker TSV，
# 最后由 bin/stats 汇总真实分位数、上下文切换与迁移统计。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
W="${W:-8}"
ROUNDS="${ROUNDS:-7}"
ITER="${ITER:-200000}"
WORKER="$ROOT/bin/worker"
STATS="$ROOT/bin/stats"

collect() {
    local mode="$1"
    local launcher="$2"
    local out="$ROOT/results/$mode"
    mkdir -p "$out"
    printf 'round\twall_ms\n' > "$out/wall.tsv"

    local r t0 t1 tsv i
    for ((r = 1; r <= ROUNDS; r++)); do
        tsv="$out/round-$r.tsv"
        printf 'wid\tdur_ms\tchecksum\tvol\tnonvol\tmigrations\tsamples\n' > "$tsv"
        t0=$(date +%s%3N)
        for ((i = 0; i < W; i++)); do
            "$launcher" "$i" >> "$tsv" &
        done
        wait
        t1=$(date +%s%3N)
        printf '%d\t%d\n' "$r" "$((t1 - t0))" >> "$out/wall.tsv"
    done

    "$STATS" "$mode" "$out/wall.tsv" "$out"/round-*.tsv | tee "$out/summary.txt"
    local uniq
    uniq=$(awk '$1 ~ /^[0-9]+$/ {print $3}' "$out"/round-*.tsv | sort -u | wc -l | tr -d ' ')
    printf 'checksum_consistency=%s unique=%s\n' \
        "$([ "$uniq" = 1 ] && echo OK || echo FAIL)" "$uniq" | tee -a "$out/summary.txt"
    echo "per-round wall time (ms):"
    cat "$out/wall.tsv"
}
