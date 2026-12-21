#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

BUILD="$ROOT/.build"
RESULTS="$ROOT/results"
READELF_OUT="$RESULTS/readelf"
rm -rf "$BUILD"
mkdir -p "$BUILD" "$READELF_OUT"

exec > >(tee "$RESULTS/run1.log") 2>&1

cleanup() {
    if [[ "${KEEP_BUILD:-0}" != "1" ]]; then
        rm -rf "$BUILD"
    fi
}
trap cleanup EXIT

for tool in gcc readelf objcopy strip sha256sum python3; do
    command -v "$tool" >/dev/null || {
        printf 'missing required tool: %s\n' "$tool" >&2
        exit 1
    }
done

printf 'ELF debug sections inventory\n'
printf 'Date (UTC): '
date -u '+%Y-%m-%d %H:%M:%S'
printf 'System: '
uname -srm
gcc --version | head -n 1
ld --version | head -n 1
readelf --version | head -n 1
python3 --version

COMMON=(-O0 -Wall -Wextra -fno-pie -no-pie -Wl,--build-id=none)
PROFILES=(g0 g1 g2 g3 g2-dwarf4 g2-zlib o2-dwarf5 o2-dwarf4)
ALL_FILES=("${PROFILES[@]}" strip-debug strip-all separated app-g2.debug)

run() {
    printf '\n$'
    printf ' %q' "$@"
    printf '\n'
    "$@"
}

elf_path() {
    case "$1" in
        g[0-9]*|o2-*) printf '.build/app-%s\n' "$1" ;;
        *) printf '.build/%s\n' "$1" ;;
    esac
}

for level in 0 1 2 3; do
    run gcc "${COMMON[@]}" "-g${level}" sample.c -o ".build/app-g${level}"
done

run gcc "${COMMON[@]}" -g2 -gdwarf-4 sample.c -o .build/app-g2-dwarf4
run gcc "${COMMON[@]}" -g2 -gz=zlib sample.c -o .build/app-g2-zlib
run gcc -O2 -Wall -Wextra -fno-pie -no-pie -Wl,--build-id=none -g2 sample.c -o .build/app-o2-dwarf5
run gcc -O2 -Wall -Wextra -fno-pie -no-pie -Wl,--build-id=none -g2 -gdwarf-4 sample.c -o .build/app-o2-dwarf4

run cp .build/app-g2 .build/strip-debug
run strip --strip-debug .build/strip-debug
run cp .build/app-g2 .build/strip-all
run strip .build/strip-all
run objcopy --only-keep-debug .build/app-g2 .build/app-g2.debug
run cp .build/app-g2 .build/separated
run strip .build/separated
run objcopy --add-gnu-debuglink=.build/app-g2.debug .build/separated

for name in g0 g1 g2 g3 g2-dwarf4 g2-zlib o2-dwarf5 o2-dwarf4 strip-debug strip-all separated app-g2.debug; do
    bin="$(elf_path "$name")"
    printf '\n$ readelf -SW %s > results/readelf/%s.sections.txt\n' "$bin" "$name"
    readelf -SW "$bin" > "$READELF_OUT/$name.sections.txt"
done

for name in g1 g2 g3 g2-dwarf4 g2-zlib o2-dwarf5 o2-dwarf4; do
    bin="$(elf_path "$name")"
    printf '\n$ readelf --debug-dump=info %s > results/readelf/%s.info.txt\n' "$bin" "$name"
    readelf --debug-dump=info "$bin" > "$READELF_OUT/$name.info.txt"
done

for level in 0 1 2 3; do
    printf '\n$ readelf --debug-dump=decodedline .build/app-g%s > results/readelf/g%s.decodedline.txt\n' "$level" "$level"
    readelf --debug-dump=decodedline ".build/app-g${level}" > "$READELF_OUT/g${level}.decodedline.txt"
done

for level in 2 3; do
    printf '\n$ readelf --debug-dump=macro .build/app-g%s > results/readelf/g%s.macro.txt\n' "$level" "$level"
    readelf --debug-dump=macro ".build/app-g${level}" > "$READELF_OUT/g${level}.macro.txt"
done

printf '\n$ readelf --debug-dump=loc .build/app-o2-dwarf5 > results/readelf/o2-dwarf5.loc.txt\n'
readelf --debug-dump=loc .build/app-o2-dwarf5 > "$READELF_OUT/o2-dwarf5.loc.txt"
printf '\n$ readelf --debug-dump=ranges .build/app-o2-dwarf5 > results/readelf/o2-dwarf5.ranges.txt\n'
readelf --debug-dump=ranges .build/app-o2-dwarf5 > "$READELF_OUT/o2-dwarf5.ranges.txt"
printf '\n$ readelf --debug-dump=loc .build/app-o2-dwarf4 > results/readelf/o2-dwarf4.loc.txt\n'
readelf --debug-dump=loc .build/app-o2-dwarf4 > "$READELF_OUT/o2-dwarf4.loc.txt"
printf '\n$ readelf --debug-dump=ranges .build/app-o2-dwarf4 > results/readelf/o2-dwarf4.ranges.txt\n'
readelf --debug-dump=ranges .build/app-o2-dwarf4 > "$READELF_OUT/o2-dwarf4.ranges.txt"

for name in g0 g1 g2 g3 g2-dwarf4 g2-zlib o2-dwarf5 o2-dwarf4 strip-debug strip-all separated; do
    run "$(elf_path "$name")"
done

: > "$RESULTS/sha256.txt"
for name in "${ALL_FILES[@]}"; do
    bin="$(elf_path "$name")"
    printf '\n$ sha256sum %s\n' "$bin"
    sha256sum "$bin" | tee -a "$RESULTS/sha256.txt"
done

run python3 summarize.py .build results/readelf results

printf '\nStored full section tables and DWARF dumps under results/readelf/.\n'
printf 'The build directory is removed on exit unless KEEP_BUILD=1.\n'
