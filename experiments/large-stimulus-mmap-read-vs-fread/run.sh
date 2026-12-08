#!/usr/bin/env bash
# Compare mmap and fread sequential/sparse scans on one fixed stimulus file.
# Deterministic correctness (record count/checksum) is asserted by verify.sh.
# Page faults, RSS and throughput are measured per short-lived process; elapsed
# times are illustration-only because host/cache state varies between runs.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
BIN="$WORK/reader"
DATA="$WORK/stimulus.bin"
SIZE_MIB=128
MATRIX="$SCRIPT_DIR/matrix.tsv"

echo "== environment =="
g++ --version | head -1
bash --version | head -1
uname -srm
echo "work_root=$WORK file_size_mib=$SIZE_MIB"
echo

g++ -std=c++17 -O2 -Wall -Wextra -pedantic "$SCRIPT_DIR/reader.cpp" -o "$BIN"
"$BIN" gen "$DATA" "$SIZE_MIB"
file_bytes=$(stat -c '%s' "$DATA")
record_count=$((file_bytes / 64))
echo "MARK generated file_bytes=$file_bytes records=$record_count"

kv() { sed -E "s/.*$1=([^ ]+).*/\1/" <<< "$2"; }

run_one() { # backend cache pattern
    local backend="$1" cache="$2" pattern="$3" output args
    if [ "$pattern" = "skip" ]; then
        args=(scan "$DATA" "$backend" "$cache" skip)
    else
        args=(scan "$DATA" "$backend" "$cache")
    fi
    output=$("$BIN" "${args[@]}")
    echo "MARK $backend-$pattern-$cache $output" >&2
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$backend" "$pattern" "$cache" \
        "$(kv records "$output")" "$(kv checksum "$output")" \
        "$(kv elapsed_ms "$output")" "$(kv throughput_mib_s "$output")" \
        "$(kv minflt "$output")" "$(kv majflt "$output")" \
        "$(kv rss_delta_kb "$output")"
}

{
    printf 'backend\tpattern\tcache\trecords\tchecksum\telapsed_ms\tthroughput_mib_s\tminflt\tmajflt\trss_delta_kb\n'
    for pattern in full skip; do
        for backend in mmap fread; do
            run_one "$backend" cold "$pattern"
            run_one "$backend" hot "$pattern"
        done
    done
} > "$MATRIX"

echo
echo "wrote $MATRIX"
