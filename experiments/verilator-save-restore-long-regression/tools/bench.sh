#!/usr/bin/env bash
# 五轮基准：冷启动 / 快照前半程 / 恢复后半程，进程内分段计时 + 进程外墙钟双口径。
set -euo pipefail
cd "$(dirname "$0")/.."
ROUNDS=${1:-5}; N=${2:-2000000}; M=${3:-1500000}
D=results/bench; mkdir -p "$D"; rm -f "$D"/*

now_ms() { date +%s%3N; }

echo -e "round\tcold_init_ms\tcold_total_ms\tsave_run_ms\tsave_ms\trestore_ms\ttail_ms\tflow_e2e_ms\tsnapshot_bytes" > "$D/bench.tsv"
for r in $(seq 1 "$ROUNDS"); do
  rm -f "$D/cold.bin" "$D/dpi.bin" "$D/snap.vmss"
  cold=$(DPI_LOG_PATH=$D/cold.bin obj_dir/cold/Vacc_model "$N" "$M" | grep RESULT)
  save=$(DPI_LOG_PATH=$D/dpi.bin obj_dir/save/Vacc_model "$M" "$D/snap.vmss" | grep RESULT)
  t0=$(now_ms)
  rest=$(DPI_LOG_PATH=$D/dpi.bin DPI_RECOVERY=replay \
    obj_dir/restore/Vacc_model "$D/snap.vmss" "$M" "$N" | grep RESULT)
  t1=$(now_ms)
  # 进程外墙钟只覆盖恢复进程（含进程启动、构造、反序列化、回放、尾部仿真）
  read -r init total <<<"$(echo "$cold" | sed -n 's/.*init_ms=\([0-9.]*\) tail_ms=[0-9.]* total_ms=\([0-9.]*\).*/\1 \2/p')"
  read -r srun sv <<<"$(echo "$save" | sed -n 's/.*run_ms=\([0-9.]*\) save_ms=\([0-9.]*\).*/\1 \2/p')"
  rms=$(echo "$rest" | sed -n 's/.*restore_ms=\([0-9.]*\).*/\1/p')
  tail=$(echo "$rest" | sed -n 's/.*tail_ms=\([0-9.]*\).*/\1/p')
  bytes=$(echo "$save" | sed -n 's/.*snapshot_bytes=\([0-9]*\).*/\1/p')
  echo -e "$r\t$init\t$total\t$srun\t$sv\t$rms\t$tail\t$((t1 - t0))\t$bytes" >> "$D/bench.tsv"
done

median() { cut -f"$1" "$D/bench.tsv" | tail -n +2 | sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}'; }
{
  echo "# medians over $ROUNDS rounds, N=$N M=$M"
  echo "cold_init_ms=$(median 2)"
  echo "cold_total_ms=$(median 3)"
  echo "save_run_ms=$(median 4)"
  echo "save_ms=$(median 5)"
  echo "restore_ms=$(median 6)"
  echo "tail_ms=$(median 7)"
  echo "restore_process_e2e_ms=$(median 8)"
  echo "snapshot_bytes=$(cut -f9 "$D/bench.tsv" | tail -n +2 | sort -n | uniq | head -1)"
  echo "init_share_of_cold=$(awk -v a="$(median 2)" -v b="$(median 3)" 'BEGIN{printf "%.4f", a/b}')"
} | tee "$D/bench-summary.txt"
cat "$D/bench.tsv"
