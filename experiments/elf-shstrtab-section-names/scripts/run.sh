#!/usr/bin/env bash
# Build one small ELF64 object, decode .shstrtab three ways, and probe
# controlled corruption copies with readelf only. Never execute the copies.
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
SCRIPTS="$ROOT/scripts"
BUILD="$ROOT/build"
RESULTS="$ROOT/results"
rm -rf "$BUILD" "$RESULTS"
mkdir -p "$BUILD" "$RESULTS"
trap 'if [ "${KEEP_BUILD:-0}" != "1" ]; then rm -rf "$BUILD"; fi' EXIT

cd "$BUILD"
cp "$SCRIPTS/section-names.c" section-names.c

echo '===== environment ====='
uname -s -m
gcc --version | sed -n '1p'
readelf --version | sed -n '1p'
ld --version | sed -n '1p'
python3 --version
date -u '+UTC %Y-%m-%d %H:%M:%S'

echo '===== build original sample ====='
echo 'COMMAND: gcc -O0 -Wall -Wextra -fno-pie -c section-names.c -o section-names.o'
gcc -O0 -Wall -Wextra -fno-pie -c section-names.c -o section-names.o
sha256sum section-names.o
stat -c 'size_bytes=%s' section-names.o

echo '===== readelf -hW section-names.o ====='
readelf -hW section-names.o | tee "$RESULTS/original.header.txt"

echo '===== readelf -SW section-names.o ====='
readelf -SW section-names.o | tee "$RESULTS/original.sections.txt"

echo '===== readelf -x .shstrtab section-names.o ====='
readelf -x .shstrtab section-names.o | tee "$RESULTS/original.shstrtab-hex.txt"

echo '===== readelf -sW section-names.o ====='
readelf -sW section-names.o | tee "$RESULTS/original.symbols.txt"

echo '===== direct Python ELF64 sh_name decode ====='
python3 "$SCRIPTS/elf_names.py" section-names.o \
  --json-output "$RESULTS/original.names.json" --assert-normal | tee "$RESULTS/original.names.txt"

echo '===== GNU readelf versus Python all-section comparison ====='
python3 "$SCRIPTS/verify_readelf.py" section-names.o | tee "$RESULTS/original.verify.txt"

run_corrupt_case() {
    local case_name=$1
    local file="$BUILD/$case_name.elf"
    echo "===== corrupt case: $case_name ====="
    python3 "$SCRIPTS/mutate_elf.py" section-names.o "$file" "$case_name"
    sha256sum "$file"

    set +e
    readelf -hW "$file" > "$RESULTS/$case_name.header.txt" 2>&1
    local h_rc=$?
    readelf -SW "$file" > "$RESULTS/$case_name.sections.txt" 2>&1
    local s_rc=$?
    readelf -sW "$file" > "$RESULTS/$case_name.symbols.txt" 2>&1
    local sym_rc=$?
    set -e

    echo "readelf -hW exit=$h_rc; first 18 lines:"
    sed -n '1,18p' "$RESULTS/$case_name.header.txt"
    echo "readelf -SW exit=$s_rc; complete output:"
    cat "$RESULTS/$case_name.sections.txt"
    echo "readelf -sW exit=$sym_rc; first 24 lines:"
    sed -n '1,24p' "$RESULTS/$case_name.symbols.txt"
    echo "CASE_RESULT $case_name h_rc=$h_rc S_rc=$s_rc sym_rc=$sym_rc"
}

run_corrupt_case name-oob
run_corrupt_case name-midstring
run_corrupt_case unterminated-last
run_corrupt_case shstrndx-not-strtab
run_corrupt_case shstrndx-oob

echo '===== all requested checks finished; mutated files were only read by readelf ====='
