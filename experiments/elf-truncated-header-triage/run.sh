#!/usr/bin/env bash
# Build one real PIE and inspect copies truncated to 0/8/16/32/64 bytes.
# Every truncation writes a new file; sample.elf is never modified.
set -uo pipefail

ROOT=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
BUILD="$ROOT/build"
RESULTS="$ROOT/results"
rm -rf "$BUILD"
mkdir -p "$BUILD" "$RESULTS"
if [ "${KEEP_BUILD:-0}" != "1" ]; then
    trap 'rm -rf "$BUILD"' EXIT
fi

cd "$BUILD" || exit 1

echo '===== environment ====='
uname -s -m
gcc --version | sed -n '1p'
readelf --version | sed -n '1p'
file --version 2>&1 | sed -n '1p'
python3 --version
date -u '+UTC %Y-%m-%d %H:%M:%S'

echo '===== build and protect original sample ====='
gcc -O2 -Wall -Wl,--build-id=none "$ROOT/sample.c" -o sample.elf || exit 1
sha256sum sample.elf
stat -c 'sample_size=%s' sample.elf
ORIGINAL_BEFORE=$(sha256sum sample.elf | awk '{print $1}')

for n in 0 8 16 32 64; do
    head -c "$n" sample.elf > "prefix-${n}.elf"
done

run_cmd() {
    local label=$1
    shift
    echo "----- ${label} -----"
    "$@" 2>&1
    local rc=$?
    echo "[exit=${rc}]"
}

for n in full 0 8 16 32 64; do
    if [ "$n" = full ]; then
        f=sample.elf
    else
        f="prefix-${n}.elf"
    fi
    echo
    echo "================ sample=${f} ================"
    stat -c 'size=%s bytes' "$f"
    sha256sum "$f"
    run_cmd "file ${f}" file "$f"
    run_cmd "readelf -hW ${f}" readelf -hW "$f"
    run_cmd "readelf -lW ${f}" readelf -lW "$f"
    run_cmd "readelf -SW ${f}" readelf -SW "$f"
    run_cmd "python3 inspect_elf.py ${f}" python3 "$ROOT/inspect_elf.py" "$f"
done

ORIGINAL_AFTER=$(sha256sum sample.elf | awk '{print $1}')
if [ "$ORIGINAL_BEFORE" = "$ORIGINAL_AFTER" ]; then
    echo 'ORIGINAL_UNCHANGED=yes'
else
    echo 'ORIGINAL_UNCHANGED=no'
    exit 1
fi

if command -v xxd >/dev/null 2>&1; then
    bash "$ROOT/xxd-record.sh"
else
    echo 'xxd=not-found-in-this-environment; run xxd-record.sh on a host with xxd while build/ is retained'
fi

echo '===== all requested inspections finished ====='
