#!/usr/bin/env bash
# 环深扫描：同一组节点规模 N，只改拓扑（环 vs 无环），看每周期成本随 N 的走势。
# 两种激励：held 单请求保持 N 拍（稳态占主导），cycle 每拍旋转（收敛趟数占主导）。
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
CYCLES="${CYCLES:-200000}"

run_sweep() {
  local stim="$1" arg="$2" out="$3"
  echo -e "N\tmode\tcycles\twall_ms\tns_per_cycle" > "$out"
  for N in 4 8 16 32; do
    for mode in loop flat; do
      top="ring_${mode}"
      rtl="$ROOT/rtl/ring_${mode}.sv"
      tb="$ROOT/cpp/tb_${mode}.cpp"
      dir="obj_dir/sweep_${N}_${mode}"
      if [ ! -x "$dir/V$top" ]; then
        verilator --cc --exe --build -O2 -Wno-fatal -Mdir "$dir" \
          --top-module "$top" -GN="$N" \
          -CFLAGS "-std=c++17 -O2 -I$ROOT/cpp -DN_OVERRIDE=$N" \
          "$rtl" "$tb" >/dev/null 2>&1
      fi
      if [ "$mode" = "loop" ]; then
        log=$("$dir"/V"$top" "$CYCLES" "results/sweep_${stim}_${N}_${mode}" "" $arg)
      else
        log=$("$dir"/V"$top" "$CYCLES" "results/sweep_${stim}_${N}_${mode}" $arg)
      fi
      line=$(echo "$log" | grep '^METRICS')
      wm=$(echo "$line" | sed -n 's/.*wall_ms=\([0-9.]*\).*/\1/p')
      ns=$(echo "$line" | sed -n 's/.*ns_per_cycle=\([0-9.]*\).*/\1/p')
      echo -e "${N}\t${mode}\t${CYCLES}\t${wm}\t${ns}" >> "$out"
      # 单点 TSV 已消费，汇总只保留 wall/ns，清理可重建回放文件
      rm -f results/sweep_${stim}_${N}_${mode}.edge.tsv \
            results/sweep_${stim}_${N}_${mode}.window.tsv \
            results/sweep_${stim}_${N}_${mode}.checksum.tsv
    done
  done
  echo "$out written (N=4,8,16,32 x loop/flat, stimulus=$stim)"
}

run_sweep held  ""           results/sweep-held.tsv
run_sweep cycle worstcycle   results/sweep-cycle.tsv
