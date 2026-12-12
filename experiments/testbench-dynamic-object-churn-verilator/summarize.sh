#!/usr/bin/env bash
# 从 results/summary.tsv 按模式计算五轮中位数、吞吐与区间，产出 results/medians.tsv
set -euo pipefail
cd "$(dirname "$0")"

SRC=results/summary.tsv
OUT=results/medians.tsv

echo -e "mode\ttxns\tmedian_elapsed_s\tmin_s\tmax_s\tthroughput_ktxn_s\tmedian_rss_kb\tctor\treinit\tgets\tputs\twraps" > "$OUT"

awk '
function median(arr, n,   i, t) {
    for (i = 1; i <= n; i++)
        for (j = i + 1; j <= n; j++)
            if (arr[j] < arr[i]) { t = arr[i]; arr[i] = arr[j]; arr[j] = t; }
    if (n % 2) return arr[(n + 1) / 2];
    return (arr[n / 2] + arr[n / 2 + 1]) / 2;
}
NR > 1 {
    m = $1
    txns[m] = $3
    t[m, ++cnt[m]] = $4
    rss[m, cnt[m]] = $5
    ctor[m] = $6
    reinit[m] = $7
    gets[m] = $9
    puts[m] = $10
    wraps[m] = $11
}
END {
    nmod = split("NEW POOL RING", order, " ")
    for (k = 1; k <= nmod; k++) {
        m = order[k]
        delete ta
        delete ra
        for (i = 1; i <= cnt[m]; i++) {
            ta[i] = t[m, i]
            ra[i] = rss[m, i]
        }
        mt = median(ta, cnt[m])
        mr = median(ra, cnt[m])
        mn = ta[1]; mx = ta[1]
        for (i = 1; i <= cnt[m]; i++) {
            if (ta[i] < mn) mn = ta[i]
            if (ta[i] > mx) mx = ta[i]
        }
        printf "%s\t%d\t%.6f\t%.6f\t%.6f\t%.1f\t%.0f\t%d\t%d\t%d\t%d\t%d\n", \
            m, txns[m], mt / 1e9, mn / 1e9, mx / 1e9, \
            txns[m] / (mt / 1e9) / 1000.0, mr, \
            ctor[m], reinit[m], gets[m], puts[m], wraps[m]
    }
}
' "$SRC" >> "$OUT"

if command -v column >/dev/null 2>&1; then
    column -t -s $'\t' "$OUT"
else
    cat "$OUT"
fi
