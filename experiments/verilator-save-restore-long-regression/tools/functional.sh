#!/usr/bin/env bash
# 功能对账：冷启动 vs 快照+恢复(replay) 的内部状态、外部文件逐项比对，
# 另测 reopen 模式内存侧校验和丢失但文件可续接的中间态。
set -euo pipefail
cd "$(dirname "$0")/.."
N=${N:-2000000}; M=${M:-1500000}
D=results/func; mkdir -p "$D"; rm -f "$D"/*

echo "== functional check N=$N M=$M =="
DPI_LOG_PATH=$D/cold.bin obj_dir/cold/Vacc_model "$N" "$M" | tee "$D/cold.log"
# 只跑到 M 的前缀文件，随后分发给两种恢复模式各自私有使用
DPI_LOG_PATH=$D/prefix.bin obj_dir/save/Vacc_model "$M" "$D/snap.vmss" | tee "$D/save.log"
cp "$D/prefix.bin" "$D/dpi.bin"
cp "$D/prefix.bin" "$D/dpi-reopen.bin"
DPI_LOG_PATH=$D/dpi.bin DPI_RECOVERY=replay \
  obj_dir/restore/Vacc_model "$D/snap.vmss" "$M" "$N" | tee "$D/restore-replay.log"
DPI_LOG_PATH=$D/dpi-reopen.bin DPI_RECOVERY=reopen \
  obj_dir/restore/Vacc_model "$D/snap.vmss" "$M" "$N" | tee "$D/restore-reopen.log"

fail=0
echo "== assertions =="
# 1) 恢复瞬间 RTL 内部状态 == 快照点（只比 cycle/lfsr/checksum，DPI 状态此刻不存在）
rtl_fields() { grep -o 'cycle=[0-9]* lfsr=[0-9a-f]* checksum=[0-9a-f]*' "$1"; }
a=$(grep 'STATE at_save' "$D/save.log" | rtl_fields /dev/stdin)
b=$(grep 'STATE restored_instant' "$D/restore-replay.log" | rtl_fields /dev/stdin)
[ "$a" = "$b" ] \
  && echo "PASS RTL state at restore point identical ($a)" || { echo "FAIL restore point"; fail=1; }
# 2) 最终 RTL 状态与冷启动一致
cold_final=$(grep 'STATE cold_final' "$D/cold.log" | grep -o 'cycle=[0-9]* lfsr=[0-9a-f]* checksum=[0-9a-f]*')
rep_final=$(grep 'STATE restore_final' "$D/restore-replay.log" | grep -o 'cycle=[0-9]* lfsr=[0-9a-f]* checksum=[0-9a-f]*')
[ "$cold_final" = "$rep_final" ] \
  && echo "PASS RTL final state matches cold run" || { echo "FAIL rtl final"; fail=1; }
# 3) replay 模式外部文件与冷启动逐字节相同
cmp "$D/cold.bin" "$D/dpi.bin" \
  && echo "PASS replay external file byte-identical to cold" || { echo "FAIL replay file"; fail=1; }
# 4) replay 模式 DPI 内存侧校验和与冷启动一致（回读历史后重建）
cold_side=$(grep 'STATE cold_final' "$D/cold.log" | grep -o 'dpi_side=[0-9a-f]*')
replay_side=$(grep 'STATE restore_final' "$D/restore-replay.log" | grep -o 'dpi_side=[0-9a-f]*')
[ "$cold_side" = "$replay_side" ] \
  && echo "PASS DPI side checksum rebuilt via replay ($cold_side)" || { echo "FAIL side checksum"; fail=1; }
# 5) reopen 模式：文件仍逐字节一致，但内存侧校验和回退为仅尾部数据
cmp "$D/cold.bin" "$D/dpi-reopen.bin" \
  && echo "PASS reopen external file byte-identical (append-only)" || { echo "FAIL reopen file"; fail=1; }
reopen_side=$(grep 'STATE restore_final' "$D/restore-reopen.log" | grep -o 'dpi_side=[0-9a-f]*')
[ "$reopen_side" != "$replay_side" ] \
  && echo "PASS reopen loses in-memory side state ($reopen_side vs $replay_side)" || { echo "FAIL side divergence"; fail=1; }
echo "functional fail=$fail"
exit "$fail"
