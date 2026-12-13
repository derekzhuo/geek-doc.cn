#!/usr/bin/env bash
# 共享初始化的真实盈亏：K 个回归任务，冷启动方案 K 次全量 vs 快照方案
# 一次初始化 + K 次私有恢复（每个恢复进程拿到快照点外部文件的私有副本）。
set -euo pipefail
cd "$(dirname "$0")/.."
N=${N:-2000000}; M=${M:-1500000}
KS=${KS:-"1 2 4 8 16"}
D=results/sweep; mkdir -p "$D"; rm -rf "$D"/*

now_ms() { date +%s%3N; }
# 共享快照只做一次
mkdir -p "$D/shared"; rm -f "$D/shared"/*
DPI_LOG_PATH=$D/shared/dpi.bin obj_dir/save/Vacc_model "$M" "$D/shared/snap.vmss" >/dev/null

echo -e "K\tcold_strategy_ms\tsnapshot_strategy_ms\tsaving_pct" > "$D/sweep-k.tsv"
for K in $KS; do
  # 冷启动方案：K 个独立全量进程
  t0=$(now_ms)
  for k in $(seq 1 "$K"); do
    mkdir -p "$D/cold-$k"; rm -f "$D/cold-$k"/*
    DPI_LOG_PATH=$D/cold-$k/dpi.bin obj_dir/cold/Vacc_model "$N" "$M" >/dev/null
  done
  t1=$(now_ms); cold_ms=$((t1 - t0))
  # 快照方案：K 个私有恢复，各自从同一快照点续跑
  t0=$(now_ms)
  for k in $(seq 1 "$K"); do
    mkdir -p "$D/rest-$k"; rm -f "$D/rest-$k"/*
    cp "$D/shared/snap.vmss" "$D/rest-$k/snap.vmss"
    cp "$D/shared/dpi.bin" "$D/rest-$k/dpi.bin"
    DPI_LOG_PATH=$D/rest-$k/dpi.bin DPI_RECOVERY=replay \
      obj_dir/restore/Vacc_model "$D/rest-$k/snap.vmss" "$M" "$N" >/dev/null
  done
  t1=$(now_ms); snap_ms=$((t1 - t0))
  pct=$(awk -v c="$cold_ms" -v s="$snap_ms" 'BEGIN{printf "%.1f", (c-s)*100/c}')
  echo -e "$K\t$cold_ms\t$snap_ms\t$pct" >> "$D/sweep-k.tsv"
done
cat "$D/sweep-k.tsv"
