#!/usr/bin/env bash
# 三形态 coverage 开销对照：基线 / 仅行覆盖 / 行+翻转覆盖
# 同一 RTL、同一 harness、同一激励序列；产物全部落 results/
set -euo pipefail
cd "$(dirname "$0")"

CLOCKS="${CLOCKS:-2000000}"
ROUNDS="${ROUNDS:-9}"
SEEDS="1 2 3"
RES=results
mkdir -p "$RES" work

echo "=== ENV ==="
date -u +"UTC=%Y-%m-%dT%H:%M:%SZ"
uname -a
g++ --version | head -1
verilator --version
nproc
echo "CLOCKS=$CLOCKS ROUNDS=$ROUNDS"

echo "=== STEP1 cold build (one-shot wall timing) ==="
rm -rf obj_base obj_line obj_full work/cov "$RES/build_times.csv"
echo "form,build_wall_s" > "$RES/build_times.csv"
for form in base line full; do
    case "$form" in
        base) target=build-base ;;
        line) target=build-line ;;
        full) target=build-full ;;
    esac
    t0=$(date +%s.%N)
    make "$target" >/dev/null
    t1=$(date +%s.%N)
    elapsed=$(awk "BEGIN{printf \"%.3f\", $t1 - $t0}")
    printf '%s,%s\n' "$form" "$elapsed" | tee -a "$RES/build_times.csv"
done

echo "=== STEP2 functional signatures (3 forms x 3 seeds, must be identical) ==="
: > "$RES/signatures.txt"
for form in base line full; do
    for seed in $SEEDS; do
        out=$(obj_$form/Vdut "$seed" "$CLOCKS")
        sig=$(echo "$out" | grep -o 'SIGNATURE=0x[0-9a-f]*')
        printf '%s seed=%s %s\n' "$form" "$seed" "$sig" | tee -a "$RES/signatures.txt"
    done
done

echo "=== STEP3 timed rounds (wall/user/sys/maxrss) ==="
echo "form,round,wall_s,user_s,sys_s,maxrss_kb,rc" > "$RES/measurements.csv"
for form in base line full; do
    for r in $(seq 1 "$ROUNDS"); do
        line=$(python3 tools/measure.py obj_$form/Vdut 1 "$CLOCKS" | grep '^MEASURE')
        wall=$(echo "$line" | sed -n 's/.*wall=\([0-9.]*\).*/\1/p')
        user=$(echo "$line" | sed -n 's/.*user=\([0-9.]*\).*/\1/p')
        sysv=$(echo "$line" | sed -n 's/.*sys=\([0-9.]*\).*/\1/p')
        rss=$(echo "$line" | sed -n 's/.*maxrss_kb=\([0-9]*\).*/\1/p')
        rc=$(echo "$line" | sed -n 's/.*rc=\([0-9]*\).*/\1/p')
        echo "$form,$r,$wall,$user,$sysv,$rss,$rc" | tee -a "$RES/measurements.csv"
    done
done

echo "=== STEP4 coverage artifacts (instrumented builds only) ==="
mkdir -p work/cov
for form in line full; do
    for seed in $SEEDS; do
        dat="work/cov/${form}_seed${seed}.dat"
        obj_$form/Vdut "$seed" "$CLOCKS" "$dat" >/dev/null
        cp "$dat" "$RES/cov_${form}_seed${seed}.dat"
    done
    verilator_coverage --write "$RES/merged_${form}.dat" \
        "$RES"/cov_${form}_seed*.dat >/dev/null
    echo "--- merged_${form} point breakdown ---" | tee "$RES/cov_parse_${form}.txt"
    python3 tools/cov_parse.py "$RES/merged_${form}.dat" | tee -a "$RES/cov_parse_${form}.txt"
done
echo "--- coverage.dat file sizes (bytes) ---" | tee "$RES/cov_sizes.txt"
wc -c "$RES"/cov_*.dat "$RES"/merged_*.dat | tee -a "$RES/cov_sizes.txt"

echo "=== STEP5 baseline produces no coverage artifacts ==="
obj_base/Vdut 1 "$CLOCKS" work/cov/should_not_exist.dat >/dev/null || true
# 基线构建未定义 VM_COVERAGE，第三个参数被忽略，不应产生任何文件
if [ -e work/cov/should_not_exist.dat ]; then
    echo "BASELINE_DAT_LEAK" | tee "$RES/baseline_check.txt"
else
    echo "BASELINE_NO_DAT_OK" | tee "$RES/baseline_check.txt"
fi
# Vdut__verFiles.dat 是 Verilator 自带的文件清单，不是覆盖率产物，需排除
find obj_base -name '*.dat' ! -name '*verFiles.dat' | tee "$RES/baseline_find.txt"

echo "=== STEP6 source-level coverage_off/on metacomment demo ==="
make cov-off-demo >/dev/null
{
    echo "with coverage_off block:"
    python3 tools/cov_parse.py work/covoff/on/coverage.dat
    echo "metacomments stripped:"
    python3 tools/cov_parse.py work/covoff/off/coverage.dat
} | tee "$RES/covoff_points.txt"

echo "=== STEP7 regression stage orchestration demo ==="
bash tools/regression_demo.sh | tee "$RES/regression.log"

echo "=== STEP8 summary ==="
python3 tools/summary.py "$RES/measurements.csv" | tee "$RES/summary.txt"
echo "RUN DONE"
