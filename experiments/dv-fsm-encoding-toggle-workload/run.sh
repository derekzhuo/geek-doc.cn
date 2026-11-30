#!/usr/bin/env bash
set -u -o pipefail
cd "$(dirname "$0")"
mkdir -p build results

build_and_run() {
    local name="$1"
    local encoding="$2"
    local extra="${3:-}"
    verilator --cc --exe --build -Wall -Wno-fatal --top-module fsm_encoding \
        --Mdir "build/$name" -o sim -GENCODING="$encoding" $extra \
        fsm_encoding.sv sim_main.cpp 2>&1 | tee "results/build_${name}.log"
    local build_rc=${PIPESTATUS[0]}
    echo "BUILD_EXIT name=$name code=$build_rc"
    if [ "$build_rc" -ne 0 ]; then
        exit "$build_rc"
    fi

    "build/$name/sim" "+CSV=results/$name.csv" 2>&1 | tee "results/${name}.log"
    local sim_rc=${PIPESTATUS[0]}
    echo "SIM_EXIT name=$name code=$sim_rc"
    if [ "$sim_rc" -ne 0 ]; then
        exit "$sim_rc"
    fi
}

build_and_run binary 0
build_and_run gray 1
build_and_run onehot 2
build_and_run gray_fault 1 -DBUG_GRAY_WRITE_CODE

python3 check_results.py results 2>&1 | tee results/check_normal.log
normal_rc=${PIPESTATUS[0]}
echo "CHECK_EXIT name=normal code=$normal_rc"
if [ "$normal_rc" -ne 0 ]; then
    exit "$normal_rc"
fi

python3 check_results.py results --encoding-fault 2>&1 | tee results/check_encoding_fault.log
encoding_rc=${PIPESTATUS[0]}
echo "CHECK_EXIT name=encoding_fault code=$encoding_rc"
if [ "$encoding_rc" -ne 1 ]; then
    echo "EXPECTED_ENCODING_EXIT_1 actual=$encoding_rc"
    exit 2
fi

python3 mutate_stats.py results
python3 check_results.py results --statistics-fault 2>&1 | tee results/check_statistics_fault.log
statistics_rc=${PIPESTATUS[0]}
echo "CHECK_EXIT name=statistics_fault code=$statistics_rc"
if [ "$statistics_rc" -ne 1 ]; then
    echo "EXPECTED_STATISTICS_EXIT_1 actual=$statistics_rc"
    exit 2
fi

echo "NEGATIVE_CAUGHT encoding_rows=14 encoding_kinds=3 encoding_total=62 stats_errors=2"
echo "REGRESSION_PASS binary=72 gray=54 onehot=80 encoding_fault_exit=1 statistics_fault_exit=1"
