#!/usr/bin/env bash
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
RESULTS="$ROOT/results"
WORK=$(mktemp -d)
mkdir -p "$RESULTS"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"
cp "$ROOT/dump-sample.c" "$ROOT/inspect_dumps.py" .
export LC_ALL=C

run() {
    echo
    echo "\$ $*"
    local rc=0
    "$@" || rc=$?
    echo "exit_code=$rc"
}

main() {
    echo '===== environment ====='
    date -u '+UTC %Y-%m-%d %H:%M:%S'
    uname -s -m
    gcc --version | sed -n '1p'
    readelf --version | sed -n '1p'
    ld --version | sed -n '1p'
    python3 --version

    echo
    echo '===== build and execute ====='
    echo '$ gcc -O0 -Wall -Wextra -fPIE -pie -Wl,--build-id=0x454c462d44554d502d3031342d52454144454c46 dump-sample.c -o dump-sample-pie'
    gcc -O0 -Wall -Wextra -fPIE -pie \
        -Wl,--build-id=0x454c462d44554d502d3031342d52454144454c46 \
        dump-sample.c -o dump-sample-pie
    echo "pie_build_exit_code=$?"
    echo '$ gcc -O0 -Wall -Wextra -fPIE -c dump-sample.c -o dump-sample.o'
    gcc -O0 -Wall -Wextra -fPIE -c dump-sample.c -o dump-sample.o
    echo "object_build_exit_code=$?"
    run ./dump-sample-pie
    stat -c 'pie_size=%s bytes' dump-sample-pie
    sha256sum dump-sample-pie
    stat -c 'object_size=%s bytes' dump-sample.o
    sha256sum dump-sample.o

    echo
    echo '===== readelf option descriptions ====='
    echo '$ readelf --help | grep -A1 -E "^  -[xpR] "'
    readelf --help | grep -A1 -E '^  -[xpR] '

    echo
    echo '===== ELF headers and section tables ====='
    run readelf -hW dump-sample-pie
    run readelf -SW dump-sample-pie
    run readelf -SW dump-sample.o
    run readelf -rW dump-sample-pie
    run readelf -rW dump-sample.o
    run readelf -nW dump-sample-pie

    COMMENT_IDX=$(readelf -SW dump-sample-pie | awk '{ for (i = 1; i <= NF; i++) if ($i == ".comment") { v = $(i-1); gsub(/[\[\]]/, "", v); print v } }')
    DYNSTR_IDX=$(readelf -SW dump-sample-pie | awk '{ for (i = 1; i <= NF; i++) if ($i == ".dynstr") { v = $(i-1); gsub(/[\[\]]/, "", v); print v } }')
    OBJ_PTR_SECTION=$(readelf -SW dump-sample.o | awk '{ for (i = 1; i <= NF; i++) if ($i ~ /^\.data\.rel\.ro/) print $i }')
    test -n "$COMMENT_IDX"
    test -n "$DYNSTR_IDX"
    test -n "$OBJ_PTR_SECTION"
    echo
    echo "comment_index=$COMMENT_IDX dynstr_index=$DYNSTR_IDX object_pointer_section=$OBJ_PTR_SECTION"

    echo
    echo '===== -x raw hexadecimal dumps ====='
    run readelf -x .comment dump-sample-pie
    run readelf -x .rodata dump-sample-pie
    run readelf -x .dynstr dump-sample-pie
    run readelf -x .note.gnu.build-id dump-sample-pie
    run readelf -x .data dump-sample-pie
    run readelf -x "$COMMENT_IDX" dump-sample-pie
    run readelf --hex-dump=.comment dump-sample-pie
    run readelf -x "$OBJ_PTR_SECTION" dump-sample.o
    run readelf -x .text dump-sample.o

    echo
    echo '===== -p printable-string dumps ====='
    run readelf -p .comment dump-sample-pie
    run readelf -p .rodata dump-sample-pie
    run readelf -p .dynstr dump-sample-pie
    run readelf -p "$DYNSTR_IDX" dump-sample-pie
    run readelf --string-dump=.dynstr dump-sample-pie
    run readelf -p .note.gnu.build-id dump-sample-pie

    echo
    echo '===== -R relocated dumps ====='
    run readelf -R .data dump-sample-pie
    run readelf -R .data.rel.ro dump-sample-pie
    run readelf -R "$OBJ_PTR_SECTION" dump-sample.o
    run readelf --relocated-dump="$OBJ_PTR_SECTION" dump-sample.o
    run readelf -R .text dump-sample.o
    run readelf -R .comment dump-sample-pie

    echo
    echo '===== selector and NOBITS edge cases ====='
    run readelf -x .no-such-section dump-sample-pie
    run readelf -x 999 dump-sample-pie
    run readelf -x all dump-sample-pie
    run readelf -x .bss dump-sample-pie
    run readelf -x .comment -p .comment dump-sample-pie

    echo
    echo '===== independent byte-level verification ====='
    echo '$ python3 inspect_dumps.py dump-sample-pie dump-sample.o'
    python3 inspect_dumps.py dump-sample-pie dump-sample.o
    echo "inspect_dumps_exit_code=$?"

    echo
    echo '===== all requested inspections finished ====='
}

main 2>&1 | tee "$RESULTS/run1.log"
