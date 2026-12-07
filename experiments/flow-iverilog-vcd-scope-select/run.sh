#!/usr/bin/env bash
# 同一 RTL/TB、同一 2000 拍激励，仅改 $dumpvars 的层次与深度，生成三档 VCD。
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p build results

iverilog -V > build/version.tmp 2>&1
head -2 build/version.tmp | tee results/version.log

for c in full dut single; do
    echo "=== CASE ${c} ==="
    iverilog -g2012 -Wall -I tb -s tb \
        -o "build/sim_${c}.vvp" rtl/dut.v "tb/tb_${c}.v"
    vvp "build/sim_${c}.vvp" 2>&1 | tee "results/sim_${c}.log"

    vars=$(grep -c '^\$var' "build/${c}.vcd" || true)
    bytes=$(wc -c < "build/${c}.vcd" | tr -d ' ')
    printf 'VAR_COUNT case=%s %s\n' "${c}" "${vars}" | tee "results/metrics_${c}.log"
    printf 'BYTE_SIZE case=%s %s\n' "${c}" "${bytes}" | tee -a "results/metrics_${c}.log"
done

python3 parse_vcd.py build/full.vcd build/dut.vcd build/single.vcd results \
    2>&1 | tee results/parse.log

{
    echo "# 三档 dump 范围实测汇总（$(date +%F)）"
    for c in full dut single; do
        grep -E 'VAR_COUNT|BYTE_SIZE' "results/metrics_${c}.log" | tr '\n' ' '
        echo
    done
    grep '^SUMMARY' results/parse.log
} | tee results/summary.txt
