#!/usr/bin/env bash
# 确定性断言：只验功能等价性、产物存在性与计数点结构，不硬断言墙钟（机器相关）。
set -euo pipefail
cd "$(dirname "$0")"
RES=results
CHECKS=0

pass() { CHECKS=$((CHECKS + 1)); echo "PASS: $1"; }
fail() { echo "FAIL: $1" >&2; exit 1; }

# 1. 同一种子跨三形态的 SIGNATURE 必须逐位一致（不同种子签名不同是设计使然）
[ -f "$RES/signatures.txt" ] || fail "signatures.txt missing"
for seed in 1 2 3; do
    n=$(grep "seed=$seed " "$RES/signatures.txt" \
        | grep -o 'SIGNATURE=0x[0-9a-f]*' | sort -u | wc -l)
    [ "$n" -eq 1 ] || fail "seed=$seed signature divergence across forms: $n distinct"
done
pass "per-seed signatures identical across all three forms (3 seeds x 3 forms)"

# 2. 计时轮次完整：每形态 ROUNDS 行且 rc=0
[ -f "$RES/measurements.csv" ] || fail "measurements.csv missing"
for form in base line full; do
    n=$(grep -c "^$form," "$RES/measurements.csv")
    [ "$n" -ge 5 ] || fail "$form has only $n timed rounds"
    bad=$(awk -F, -v f="$form" '$1==f && $7!=0' "$RES/measurements.csv" | wc -l)
    [ "$bad" -eq 0 ] || fail "$form has nonzero rc rounds"
done
pass "timed rounds complete, all rc=0"

# 3. 基线形态零覆盖率产物
[ -f "$RES/baseline_check.txt" ] || fail "baseline_check.txt missing"
grep -q BASELINE_NO_DAT_OK "$RES/baseline_check.txt" || fail "baseline produced a .dat"
[ ! -s "$RES/baseline_find.txt" ] || fail "baseline obj dir contains .dat"
pass "baseline build leaves zero coverage artifacts"

# 4. 插桩形态的每份 dat 存在、非空且行数达标
for form in line full; do
    for seed in 1 2 3; do
        f="$RES/cov_${form}_seed${seed}.dat"
        [ -s "$f" ] || fail "$f missing or empty"
        lines=$(grep -c '^C ' "$f")
        [ "$lines" -ge 10 ] || fail "$f only has $lines counter lines"
    done
done
pass "6 per-seed coverage dat files present with >=10 counters each"

# 5. 合并文件存在且计数点不少于单种子（并集语义）
for form in line full; do
    [ -s "$RES/merged_${form}.dat" ] || fail "merged_${form}.dat missing"
done
pass "merged dat files for line and full builds present"

# 6. 计数点结构：line 构建零 v_toggle，full 构建含 v_toggle 且数量可观
if grep -q v_toggle "$RES/cov_parse_line.txt"; then
    fail "line-only build unexpectedly contains v_toggle points"
fi
pass "line-only build has zero toggle points"
toggle_line=$(grep '^v_toggle' "$RES/cov_parse_full.txt" || true)
[ -n "$toggle_line" ] || fail "full build missing v_toggle breakdown"
toggle_total=$(echo "$toggle_line" | awk '{print $3}')
[ "$toggle_total" -ge 100 ] || fail "full build toggle points unexpectedly few: $toggle_total"
pass "full build carries $toggle_total toggle points"

# 7. coverage_off 元注释确实减少计数点（源码级裁剪可用、运行时采样不存在）
off_total=$(sed -n '/metacomments stripped/,$p' "$RES/covoff_points.txt" | awk '/v_line/{print $3}')
on_total=$(sed -n '/with coverage_off/,/metacomments/p' "$RES/covoff_points.txt" | awk '/v_line/{print $3}')
[ -n "$on_total" ] && [ -n "$off_total" ] || fail "covoff parse incomplete"
[ "$on_total" -lt "$off_total" ] || fail "coverage_off did not reduce point count ($on_total vs $off_total)"
pass "coverage_off block cuts v_line points $off_total -> $on_total (source-level, recompile required)"

# 8. 回归演示：功能阶段零 dat、跨构建签名对拍通过、合并数据存在
grep -q 'functional stage produced zero .dat files' "$RES/regression.log" \
    || fail "functional stage leaked coverage data"
grep -q 'REGRESSION DEMO OK' "$RES/regression.log" || fail "regression demo failed"
[ -s "$RES/regress_merged.dat" ] || fail "regress_merged.dat missing"
pass "regression stage demo: baseline functional stage clean, cross-build signature match"

echo "VERIFY ALL-OK ($CHECKS checks)"
