#!/usr/bin/env bash
# Build real samples and cross-check ELF table offsets with GNU readelf.
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
BUILD="$ROOT/build"
RESULTS="$ROOT/results"
rm -rf "$BUILD"
mkdir -p "$BUILD" "$RESULTS"
trap 'if [ "${KEEP_BUILD:-0}" != "1" ]; then rm -rf "$BUILD"; fi' EXIT

cd "$BUILD"
cp "$ROOT/hello.c" hello.c

echo '===== environment ====='
uname -s -m
gcc --version | sed -n '1p'
readelf --version | sed -n '1p'
python3 --version
dpkg-query -W -f='coreutils ${Version}\n' coreutils 2>/dev/null || true
date -u '+UTC %Y-%m-%d %H:%M:%S'

echo '===== build small C samples ====='
gcc -O2 -Wall hello.c -o hello-pie
gcc -m32 -c hello.c -o hello32.o
cp /bin/true true.system
python3 "$ROOT/gen_extended_elf.py" extended-numbering.elf

for name in hello-pie hello32.o true.system extended-numbering.elf; do
    echo "===== $name sha256 ====="
    sha256sum "$name"
    echo "----- readelf -hW $name -----"
    readelf -hW "$name"
    echo "----- independent offset calculation $name -----"
    python3 "$ROOT/elf_tables.py" "$name" --json-output "$RESULTS/$name.elf.json"
    echo "----- GNU readelf cross-check $name -----"
    python3 "$ROOT/verify_readelf.py" "$name"
done

echo '===== readelf -lW hello-pie (first 24 lines) ====='
readelf -lW hello-pie | sed -n '1,24p'
echo '===== readelf -SW hello-pie ====='
readelf -SW hello-pie
readelf -lW hello-pie > "$RESULTS/hello-pie.program-headers.txt"
readelf -SW hello-pie > "$RESULTS/hello-pie.section-headers.txt"
readelf -hW hello-pie > "$RESULTS/hello-pie.header.txt"
readelf -hW hello32.o > "$RESULTS/hello32.header.txt"
readelf -hW true.system > "$RESULTS/true.header.txt"
readelf -hW extended-numbering.elf > "$RESULTS/extended-numbering.header.txt"

echo '===== all requested checks finished ====='
