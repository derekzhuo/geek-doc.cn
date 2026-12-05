#!/usr/bin/env bash
# 读取 results/latest/summary.tsv，按配置取五轮 wall/user 中位数，
# 并换算相对 PER 基线的加速比与 DPI 调用次数。
set -euo pipefail
cd "$(dirname "$0")"

TSV=results/latest/summary.tsv
awk -F'\t' '
  function med(arr, n,   i, a) {
    for (i = 1; i <= n; i++) a[i] = arr[i]
    # 插入排序，轮数固定为 5
    for (i = 2; i <= n; i++) {
      key = a[i]; j = i - 1
      while (j >= 1 && a[j] > key) { a[j+1] = a[j]; j-- }
      a[j+1] = key
    }
    return a[int((n+1)/2)]
  }
  NR == 1 { next }
  {
    key = $1 ":" $2
    mode[key] = $1; block[key] = $2; calls[key] = $8
    split($4, t, ":")
    wall[key, ++n[key]] = t[1] * 60 + t[2]
    user[key, ++nu[key]] = $5 + 0
    rss[key, ++nr[key]] = $7 + 0
    keys[key] = 1
  }
  END {
    printf "%-6s %8s %10s %10s %10s %12s %8s\n", "mode", "block", "wall_med", "user_med", "rss_kb", "calls", "speedup"
    # 逐键求中位数
    for (k in keys) {
      delete tmp
      for (i = 1; i <= n[k]; i++) tmp[i] = wall[k, i]
      wm = med(tmp, n[k])
      delete tmp
      for (i = 1; i <= nu[k]; i++) tmp[i] = user[k, i]
      um = med(tmp, nu[k])
      delete tmp
      for (i = 1; i <= nr[k]; i++) tmp[i] = rss[k, i]
      rm = med(tmp, nr[k])
      wall_med[k] = wm; user_med[k] = um; rss_med[k] = rm
      if (mode[k] == "PER") per_wall = wm
    }
    # 固定输出顺序
    split("NONE:0 PER:0 BATCH:1 BATCH:4 BATCH:7 BATCH:16 BATCH:64 BATCH:256 BATCH:1024 BATCH:4096 BATCH:16384 BATCH:65536", order, " ")
    for (idx = 1; idx <= 12; idx++) {
      k = order[idx]
      printf "%-6s %8s %10.2f %10.2f %10d %12d %7.2fx\n", mode[k], block[k], wall_med[k], user_med[k], rss_med[k], calls[k], per_wall / wall_med[k]
    }
  }
' "$TSV"
