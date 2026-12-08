#!/usr/bin/env bash
# LC046: separate ccache miss causes (empty cache vs changed source) from
# cache-read latency under block IO pressure. All work happens in mktemp.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'kill $(jobs -p) 2>/dev/null || true; rm -rf "$WORK"' EXIT
cp -r "$SRC_DIR/src" "$WORK/src"
cp "$SRC_DIR/pressure_reader.c" "$WORK/"
cp "$SRC_DIR/sampler.sh" "$WORK/"

export CCACHE_DIR="$WORK/ccache"
mkdir -p "$WORK/build" "$WORK/logs" "$WORK/samples"
MATRIX="$SRC_DIR/matrix.tsv"

echo "work_root=$WORK ccache=$(ccache --version | head -1)"
ccache -C >/dev/null

stop_pid() {
    local pid=$1
    kill "$pid" 2>/dev/null || true
    local i
    for i in 1 2 3 4 5 6 7 8 9 10; do
        kill -0 "$pid" 2>/dev/null || return 0
        sleep 0.1
    done
    kill -9 "$pid" 2>/dev/null || true
}

build_project() {
    rm -rf "$WORK/build"
    mkdir -p "$WORK/build"
    local i
    for i in 0 1 2 3 4 5 6 7; do
        ccache g++ -std=c++17 -O2 -Wall -Wextra -c \
            "$WORK/src/mod$i.cpp" -o "$WORK/build/mod$i.o"
    done
    g++ -std=c++17 "$WORK"/build/mod*.o "$WORK/src/main.cpp" -o "$WORK/build/app"
    "$WORK/build/app"
}

stat_field() {
    local file=$1 label=$2
    grep -m1 "$label" "$file" | awk -F: '{print $2}' | awk -F/ '{print $1}' | tr -d ' '
}

run_scenario() {
    local tag=$1
    shift
    ccache -z >/dev/null
    local samp="$WORK/samples/$tag.tsv"
    : >"$samp"
    bash "$WORK/sampler.sh" "$samp" &
    local sampler_pid=$!
    local t0 t1 output checksum
    t0=$(date +%s%3N)
    output=$("$@")
    t1=$(date +%s%3N)
    stop_pid "$sampler_pid"

    local stats="$WORK/logs/$tag.stats"
    ccache -s >"$stats"
    local cacheable hits misses elapsed rd_max wr_max
    cacheable=$(stat_field "$stats" 'Cacheable calls')
    hits=$(stat_field "$stats" '^  Hits:')
    misses=$(stat_field "$stats" '^  Misses:')
    elapsed=$((t1 - t0))
    rd_max=$(awk '{ if ($1 > m) m = $1 } END { print m + 0 }' "$samp")
    wr_max=$(awk '{ if ($2 > m) m = $2 } END { print m + 0 }' "$samp")
    checksum=${output#lc046 checksum=}
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$tag" "$cacheable" "$hits" "$misses" "$elapsed" "$rd_max" "$wr_max" "$checksum" \
        >>"$MATRIX"
    echo "MARK $tag cacheable=$cacheable hits=$hits misses=$misses elapsed_ms=$elapsed disk_rd_sect_max=$rd_max disk_wr_sect_max=$wr_max checksum=$checksum" >&2
}

body_prefill() { build_project; }
body_hot() { build_project; }
body_cold() {
    ccache -C >/dev/null
    build_project
}
body_changed() {
    cat >>"$WORK/src/mod3.cpp" <<'EOF'

std::uint64_t lc046_changed_marker() { return 0x4c43303436ULL; }
EOF
    build_project
}

# Pressure workload: 256 MiB file re-read with fadvise DONTNEED each pass.
gcc -O2 -Wall -Wextra "$WORK/pressure_reader.c" -o "$WORK/pressure_reader"
dd if=/dev/zero of="$WORK/big.bin" bs=1M count=256 status=none
body_pressure() {
    "$WORK/pressure_reader" "$WORK/big.bin" &
    local helper_pid=$!
    sleep 0.3
    build_project
    stop_pid "$helper_pid"
}

{
    printf 'scenario\tcacheable\thits\tmisses\telapsed_ms\tdisk_rd_sect_max\tdisk_wr_sect_max\tchecksum\n'
} >"$MATRIX"

run_scenario prefill body_prefill
run_scenario hot body_hot
run_scenario cold body_cold
run_scenario changed body_changed
run_scenario pressure body_pressure

rm -rf "$SRC_DIR/run-evidence"
mkdir -p "$SRC_DIR/run-evidence"
cp -r "$WORK/logs" "$WORK/samples" "$SRC_DIR/run-evidence/"
echo "wrote $MATRIX"
echo "evidence $SRC_DIR/run-evidence"
