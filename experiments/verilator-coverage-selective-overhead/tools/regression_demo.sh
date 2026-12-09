#!/usr/bin/env bash
# 回归阶段选择性开启的真实形态：插桩是编译期能力，无法在同一二进制里按测试关闭，
# 工程做法是维护两个构建——功能阶段全员跑基线快二进制，覆盖率阶段只让指定测试
# 跑插桩二进制并落盘，最后合并。本脚本把两个阶段完整演一遍。
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=work/regress
rm -rf "$WORK"
mkdir -p "$WORK/functional" "$WORK/coverage"

echo "--- stage A: functional regression on baseline (no instrumentation) ---"
for seed in 1 2 3; do
    obj_base/Vdut "$seed" 2000000 > "$WORK/functional/seed${seed}.out"
done
sig_a=$(grep -h -o 'SIGNATURE=0x[0-9a-f]*' "$WORK"/functional/*.out | sort -u | wc -l)
echo "distinct signatures across baseline seeds: $sig_a (expect 3, seeds differ by design)"
if find "$WORK/functional" -name '*.dat' | grep -q .; then
    echo "FUNCTIONAL_STAGE_DAT_LEAK"; exit 1
fi
echo "functional stage produced zero .dat files"

echo "--- stage B: coverage stage on instrumented build (selected tests only) ---"
# 只把 seed 1、2 选为覆盖率测试；seed 3 仍在功能阶段跑，但不产覆盖率数据
for seed in 1 2; do
    obj_full/Vdut "$seed" 2000000 "$WORK/coverage/seed${seed}.dat" >/dev/null
done
verilator_coverage --write "$WORK/coverage/merged.dat" \
    "$WORK"/coverage/seed*.dat >/dev/null
python3 tools/cov_parse.py "$WORK/coverage/merged.dat"
cp "$WORK/coverage/merged.dat" results/regress_merged.dat

echo "--- stage C: cross-check signatures between the two builds ---"
for seed in 1 2; do
    obj_full/Vdut "$seed" 2000000 > "$WORK/coverage/seed${seed}.out"
    s_base=$(grep -o 'SIGNATURE=0x[0-9a-f]*' "$WORK/functional/seed${seed}.out")
    s_full=$(grep -o 'SIGNATURE=0x[0-9a-f]*' "$WORK/coverage/seed${seed}.out")
    if [ "$s_base" = "$s_full" ]; then
        echo "seed=$seed signature match: $s_base"
    else
        echo "seed=$seed SIGNATURE MISMATCH $s_base vs $s_full"; exit 1
    fi
done
echo "REGRESSION DEMO OK"
