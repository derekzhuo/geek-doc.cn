#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build results

{
    g++ --version | sed -n '1p'
    iverilog -V 2>&1 | sed -n '1p'
    python3 --version

    printf '== build C++ models with UBSan ==\n'
    g++ -std=c++17 -O0 -g -fsanitize=shift -fno-omit-frame-pointer \
        ref_model.cpp -o build/ref_model
    g++ -std=c++17 -O0 -g -fsanitize=shift -fno-omit-frame-pointer \
        conversion_probe.cpp -o build/conversion_probe

    printf '== compile and run RTL ==\n'
    iverilog -g2012 -Wall -o build/shift8_tb rtl/shift8.sv tb/tb_shift8.sv
    vvp build/shift8_tb +VECTORS=vectors.txt > results/rtl-sim.log
    grep '^CASE ' results/rtl-sim.log > results/rtl.out

    printf '== run naive and fixed C++ models on the same vectors ==\n'
    UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=0:abort_on_error=0 \
        ./build/ref_model naive vectors.txt > results/naive.out 2> results/naive-ubsan.log
    UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=0:abort_on_error=0 \
        ./build/ref_model fixed vectors.txt > results/fixed.out 2> results/fixed-ubsan.log
    ./build/conversion_probe > results/conversion.log

    if [ "$(uname -m)" = "x86_64" ]; then
        python3 verify_results.py --archived-x86
    else
        python3 verify_results.py
    fi
} 2>&1 | tee results/run.log
