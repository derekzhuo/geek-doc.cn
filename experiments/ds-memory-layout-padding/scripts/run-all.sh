#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p results/raw

LOG=results/run1.log
RAW=results/raw
: > "$LOG"

log() {
    printf '%s\n' "$*" | tee -a "$LOG"
}

first_line() {
    "$@" 2>&1 | { IFS= read -r line; printf '%s\n' "$line"; }
}

log '$ bash scripts/run-all.sh'
log "run_utc=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
log "system=$(uname -srm)"
if [[ -r /proc/cpuinfo ]]; then
    cpu_model=$(grep -m1 '^model name' /proc/cpuinfo | cut -d: -f2- | sed 's/^ //')
    log "cpu_model=${cpu_model}"
fi
if [[ -r /proc/loadavg ]]; then
    read -r load1 load5 load15 _ < /proc/loadavg
    log "loadavg_1_5_15=${load1} ${load5} ${load15}"
fi
for file in /sys/fs/cgroup/cpu.max /sys/fs/cgroup/memory.max; do
    if [[ -r "$file" ]]; then
        value=$(cat "$file")
        log "cgroup_$(basename "$file")=${value}"
    fi
done
log "gxx_version=$(first_line g++ --version)"
if command -v clang++ >/dev/null 2>&1; then
    log "clangxx_version=$(first_line clang++ --version)"
else
    log 'clangxx_version=NOT INSTALLED in geek-eda:ccache; no Clang result is reported'
fi
log "gcc_version=$(first_line gcc --version)"
log 'c_flags=-std=c11 -O2 -g -Wall -Wextra -Werror -Wpedantic'
log 'cxx_flags=-std=c++17 -O2 -g -Wall -Wextra -Werror -Wpedantic'
log 'timing=CLOCK_MONOTONIC via std::chrono::steady_clock; arrays aligned to 64 bytes'
log 'rounds=9; one warm-up per kernel; layout order rotated; hot scan then all-fields scan'

make clean >/dev/null
make -j2 all > "${RAW}/build.log" 2>&1 || { cat "${RAW}/build.log"; exit 1; }
./build/test-layouts >> "$LOG"
for compiler in gcc g++; do
    log "--- layout check: $compiler ---"
    "./build/layout-${compiler}" >> "$LOG" 2>&1
done

if make sanitize > "${RAW}/sanitize.log" 2>&1; then
    log 'SANITIZER PASS: AddressSanitizer and UndefinedBehaviorSanitizer'
else
    cat "${RAW}/sanitize.log"
    exit 1
fi

./build/bench-g++ --n 4000000 --rounds 9 \
    > "${RAW}/g++-same-n.log"
grep -E '^(BENCH|ELEMENT|SUMMARY)' "${RAW}/g++-same-n.log" >> "$LOG"

if command -v clang++ >/dev/null 2>&1; then
    make layout-clang++ bench-clang++ >> "${RAW}/build.log" 2>&1
    ./build/layout-clang++ >> "$LOG" 2>&1
    ./build/bench-clang++ --n 4000000 --rounds 9 \
        > "${RAW}/clang++-same-n.log"
    grep -E '^(BENCH|ELEMENT|SUMMARY)' "${RAW}/clang++-same-n.log" >> "$LOG"
fi

./build/bench-g++ --n 4000000 --rounds 9 --budget-bytes 96000000 \
    > "${RAW}/g++-equal-span.log"
grep -E '^(BENCH|ELEMENT|SUMMARY)' "${RAW}/g++-equal-span.log" >> "$LOG"

sha256sum "${RAW}"/*.log > results/SHA256SUMS
log 'RUN STATUS: PASS; raw round records are in results/raw/'
