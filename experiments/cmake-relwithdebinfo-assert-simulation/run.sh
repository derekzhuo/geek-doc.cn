#!/usr/bin/env bash
# Reproduces the build-type / assertion visibility matrix.
# All output lands in run1.log; build trees are ignored by git.
set -u
cd "$(dirname "$0")"
LOG=run1.log
: > "$LOG"

step() { printf '\n===== %s =====\n' "$1" | tee -a "$LOG"; }
run() {
    printf '+ %s\n' "$*" | tee -a "$LOG"
    "$@" >>"$LOG" 2>&1
}

cmake --version | head -1
"${CXX:-c++}" --version | head -1

CONFIGS=(debug release relwithdebinfo)
TYPES=(Debug Release RelWithDebInfo)

# --- S1: three standard build types -----------------------------------------
step "S1 configure and build Debug / Release / RelWithDebInfo"
for i in 0 1 2; do
    cfg=${CONFIGS[$i]}
    typ=${TYPES[$i]}
    rm -rf "build-$cfg"
    run cmake -S . -B "build-$cfg" -G Ninja -DCMAKE_BUILD_TYPE="$typ"
    run cmake --build "build-$cfg"
done

step "S1 actual compile flags per config (from compile_commands.json)"
for cfg in "${CONFIGS[@]}"; do
    printf -- '--- %s ---\n' "$cfg" | tee -a "$LOG"
    grep -E -o '(-O[0-9s]|-g|-DNDEBUG)' "build-$cfg/compile_commands.json" | sort -u | tr '\n' ' ' >>"$LOG"
    printf '\n' >>"$LOG"
done

# --- S2: throughput on the normal workload ----------------------------------
step "S2 normal run: NDEBUG state and throughput"
for cfg in "${CONFIGS[@]}"; do
    printf -- '--- %s ---\n' "$cfg" | tee -a "$LOG"
    run "./build-$cfg/sim"
done

# --- S3: injected failure — which check actually stops the process ----------
step "S3 inject failure: assert vs SIM_CHECK (rc and stderr recorded)"
for cfg in "${CONFIGS[@]}"; do
    printf -- '--- %s ---\n' "$cfg" | tee -a "$LOG"
    "./build-$cfg/sim" fail >>"$LOG" 2>&1
    printf 'exit rc = %d\n' "$?" | tee -a "$LOG"
done

# --- S4: CI boundary — RelWithDebInfo with NDEBUG stripped ------------------
step "S4 custom RelWithDebInfo without NDEBUG keeps -O2 -g and re-enables assert"
rm -rf build-relwithassert
run cmake -S . -B build-relwithassert -G Ninja \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DCMAKE_CXX_FLAGS_RELWITHDEBINFO="-O2 -g"
run cmake --build build-relwithassert
grep -E -o '(-O[0-9s]|-g|-DNDEBUG)' build-relwithassert/compile_commands.json | sort -u | tr '\n' ' ' >>"$LOG"
printf '\n' >>"$LOG"
run ./build-relwithassert/sim
./build-relwithassert/sim fail >>"$LOG" 2>&1
printf 'fail-mode exit rc = %d (expect SIGABRT=134, assert fires again)\n' "$?" | tee -a "$LOG"

step "ALL SCENARIOS COMPLETE"
