#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
printf '%s\n' './run.sh'
mkdir -p build results

if command -v verilator >/dev/null 2>&1; then
    TOOL=(verilator)
    RUN=()
    CPP_SOURCE="$PWD/sim_exit.cpp"
else
    TOOL=(docker run --rm -v "$PWD:/work" -w /work geek-eda:0.2 verilator)
    RUN=(docker run --rm -v "$PWD:/work" -w /work geek-eda:0.2)
    CPP_SOURCE=/work/sim_exit.cpp
fi

"${TOOL[@]}" --version

compile_case() {
    local name="$1"
    shift
    echo "COMPILE name=$name options=$*"
    "${TOOL[@]}" --binary --timing -Wall -Wno-fatal --top-module tb_activity \
        --Mdir "build/$name" -o sim "$@" activity_dut.sv tb_activity.sv "$CPP_SOURCE" \
        >"results/$name.compile.log" 2>&1
}

run_case() {
    local name="$1"
    local binary="$2"
    local rc
    echo "SIM name=$name binary=$binary csv=results/$name.csv"
    set +e
    "${RUN[@]}" "$binary" "+CSV=results/$name.csv" >"results/$name.log" 2>&1
    rc=$?
    set -e
    printf '%s\n' "$rc" >"results/$name.exit"
    echo "SIM_EXIT name=$name code=$rc"
    cat "results/$name.log"
    echo "CSV name=$name"
    cat "results/$name.csv"
}

compile_case ce -GUSE_GATED=0
compile_case gated -GUSE_GATED=1
compile_case fault -GUSE_GATED=1 -DBUG_GATING_DIRECT_AND
run_case ce build/ce/sim
run_case gated build/gated/sim
run_case fault build/fault/sim
run_case recovery build/gated/sim

python3 validate_results.py results
echo "REGRESSION_PASS ce_exit=0 gated_exit=0 fault_exit=1 recovery_exit=0 recovery_matches_gated=yes"
