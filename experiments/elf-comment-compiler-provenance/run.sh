#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

if [[ "$(uname -s)" == "Darwin" && "${LINUX_IN_CONTAINER:-0}" != "1" ]]; then
    exec bash run-docker.sh
fi

BUILD="$ROOT/.build"
RESULTS="$ROOT/results"
READELF_OUT="$RESULTS/readelf"
CLANG_OBJECT=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --clang-object)
            CLANG_OBJECT="$2"
            shift 2
            ;;
        *)
            printf 'unknown argument: %s\n' "$1" >&2
            exit 2
            ;;
    esac
done

rm -rf "$BUILD" "$READELF_OUT"
mkdir -p "$BUILD" "$READELF_OUT"
if [[ -n "$CLANG_OBJECT" && "$CLANG_OBJECT" != "$BUILD/provenance-clang-prebuilt.o" ]]; then
    cp "$CLANG_OBJECT" "$BUILD/provenance-clang-prebuilt.o"
    CLANG_OBJECT="$BUILD/provenance-clang-prebuilt.o"
fi
: > "$RESULTS/sha256.txt"

if [[ "${EXTERNAL_LOG:-0}" != "1" ]]; then
    exec > >(tee "$RESULTS/run1.log") 2>&1
fi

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

run() {
    printf '\n$'
    printf ' %q' "$@"
    printf '\n'
    "$@"
}

printf 'ELF .comment and DW_AT_producer provenance experiment\n'
printf 'Date (UTC): '
date -u '+%Y-%m-%d %H:%M:%S'
printf 'System: '
uname -srm
gcc --version | head -n 1
ld --version | head -n 1
readelf --version | head -n 1
python3 --version
if [[ -n "$CLANG_OBJECT" ]]; then
    printf 'Clang object supplied by the host phase: %s\n' "$CLANG_OBJECT"
elif command -v clang >/dev/null 2>&1; then
    clang --version | head -n 3
    CLANG_OBJECT="$BUILD/provenance-clang-prebuilt.o"
    run clang --target=x86_64-unknown-linux-gnu -fno-pic -fno-pie -O0 -g2 \
        -c provenance.c -o "$CLANG_OBJECT"
else
    printf 'Clang: unavailable; GCC-only checks will run and mixed-compiler checks are skipped\n'
fi

CFLAGS=(-Wall -Wextra -fno-pie -no-pie)
LDFLAGS=(-Wl,--build-id=sha1)

run gcc "${CFLAGS[@]}" -O0 -c provenance.c -o "$BUILD/gcc-O0.o"
run gcc "${CFLAGS[@]}" -O2 -c provenance.c -o "$BUILD/gcc-O2.o"
run gcc "${CFLAGS[@]}" -O0 -g2 -c provenance.c -o "$BUILD/gcc-O0-g.o"
run gcc "${CFLAGS[@]}" -O2 -g2 -frecord-gcc-switches \
    -DPROVENANCE_CHANNEL=lab -c provenance.c -o "$BUILD/gcc-O2-frecord.o"
run gcc "${CFLAGS[@]}" -O2 -c main.c -o "$BUILD/main.o"
run gcc "${CFLAGS[@]}" -O2 "$BUILD/main.o" "$BUILD/gcc-O2.o" \
    "${LDFLAGS[@]}" -o "$BUILD/app-gcc"
run gcc "${CFLAGS[@]}" -O0 -g2 main.c provenance.c \
    "${LDFLAGS[@]}" -o "$BUILD/app-gcc-g"

PRIMARY_NAME=app-gcc
if [[ -n "$CLANG_OBJECT" ]]; then
    PRIMARY_NAME=app-mixed
    run gcc "${CFLAGS[@]}" "$BUILD/main.o" "$CLANG_OBJECT" \
        "${LDFLAGS[@]}" -o "$BUILD/app-mixed"
    run "$BUILD/app-mixed"
    printf 'app-mixed exit status: 0\n'
fi
run "$BUILD/app-gcc"
printf 'app-gcc exit status: 0\n'

run cp "$BUILD/$PRIMARY_NAME" "$BUILD/app-mixed-strip"
run strip --strip-all "$BUILD/app-mixed-strip"
run cp "$BUILD/$PRIMARY_NAME" "$BUILD/app-mixed-no-comment"
run objcopy --remove-section .comment "$BUILD/app-mixed-no-comment"
run cp "$BUILD/$PRIMARY_NAME" "$BUILD/app-mixed-patched"
run python3 patch_comment.py "$BUILD/$PRIMARY_NAME" "$BUILD/app-mixed-patched" 13.3.0 12.3.0

for name in gcc-O0.o gcc-O2.o gcc-O0-g.o gcc-O2-frecord.o app-gcc app-gcc-g \
            provenance-clang-prebuilt.o \
            app-mixed app-mixed-strip app-mixed-no-comment app-mixed-patched; do
    [[ -f "$BUILD/$name" ]] || continue
    run readelf -SW "$BUILD/$name" > "$READELF_OUT/$name.sections.txt"
    printf '\n$ readelf -SW %s > results/readelf/%s.sections.txt\n' "$BUILD/$name" "$name"
done

for name in gcc-O0.o gcc-O2.o gcc-O0-g.o gcc-O2-frecord.o \
            provenance-clang-prebuilt.o app-mixed \
            app-mixed-strip app-mixed-no-comment app-mixed-patched; do
    [[ -f "$BUILD/$name" ]] || continue
    printf '\n===== .comment: %s =====\n' "$name"
    run readelf -x .comment "$BUILD/$name" | tee "$READELF_OUT/$name.comment.hex.txt"
    run readelf -p .comment "$BUILD/$name" | tee "$READELF_OUT/$name.comment.strings.txt"
done

for name in gcc-O0-g.o gcc-O2-frecord.o provenance-clang-prebuilt.o app-gcc-g app-mixed; do
    [[ -f "$BUILD/$name" ]] || continue
    run readelf --debug-dump=info "$BUILD/$name" > "$READELF_OUT/$name.info.txt"
    printf '\n===== DWARF producer/location: %s =====\n' "$name"
    run grep -E 'DW_AT_(producer|name|comp_dir)' "$READELF_OUT/$name.info.txt" || true
done

printf '\n===== explicit GCC switch record =====\n'
run readelf -p .GCC.command.line "$BUILD/gcc-O2-frecord.o" \
    | tee "$READELF_OUT/gcc-O2-frecord.gcc-command-line.txt" || true

mkdir -p "$BUILD/path-a" "$BUILD/path-b" "$BUILD/path-c"
run cp provenance.c "$BUILD/path-a/provenance.c"
run cp provenance.c "$BUILD/path-b/provenance.c"
run cp provenance.c "$BUILD/path-c/provenance.c"
for name in path-a path-b; do
    printf '\n$ (cd %s && gcc %q -O0 -g2 -c provenance.c -o provenance.o)\n' \
        "$BUILD/$name" "${CFLAGS[*]}"
    (
        cd "$BUILD/$name"
        gcc "${CFLAGS[@]}" -O0 -g2 -c provenance.c -o provenance.o
    )
    run readelf --debug-dump=info "$BUILD/$name/provenance.o" \
        > "$READELF_OUT/$name.info.txt"
    run grep -E 'DW_AT_(producer|name|comp_dir)' "$READELF_OUT/$name.info.txt" || true
    run readelf -p .comment "$BUILD/$name/provenance.o" \
        | tee "$READELF_OUT/$name.comment.strings.txt"
done
printf '\n$ (cd %s && gcc ... -fdebug-prefix-map=%s=/virtual/provenance-build ...)\n' \
    "$BUILD/path-c" "$BUILD/path-c"
(
    cd "$BUILD/path-c"
    gcc "${CFLAGS[@]}" -O0 -g2 \
        "-fdebug-prefix-map=$PWD=/virtual/provenance-build" \
        -c provenance.c -o provenance.o
)
run readelf --debug-dump=info "$BUILD/path-c/provenance.o" \
    > "$READELF_OUT/path-c.info.txt"
run grep -E 'DW_AT_(producer|name|comp_dir)' "$READELF_OUT/path-c.info.txt" || true

printf '\n===== Build IDs after strip, section removal and byte patch =====\n'
for name in app-mixed app-mixed-strip app-mixed-no-comment app-mixed-patched; do
    [[ -f "$BUILD/$name" ]] || continue
    printf '%s: ' "$name"
    readelf -nW "$BUILD/$name" | grep 'Build ID' || true
done | tee "$RESULTS/build-id.txt"

printf '\n===== system ELF files =====\n'
for exe in /bin/true /bin/ls /bin/bash /usr/bin/gcc; do
    leaf="$(basename "$exe")"
    run readelf -p .comment "$exe" | tee "$READELF_OUT/system-$leaf.comment.strings.txt" || true
done
CRTBEGIN="$(gcc -print-file-name=crtbegin.o)"
printf 'crtbegin.o: %s\n' "$CRTBEGIN"
run readelf -p .comment "$CRTBEGIN" | tee "$READELF_OUT/crtbegin.comment.strings.txt"

printf '\n===== SHA-256 =====\n'
ELF_FOR_HASH=("$BUILD/gcc-O0.o" "$BUILD/gcc-O2.o" "$BUILD/gcc-O0-g.o" \
    "$BUILD/gcc-O2-frecord.o" "$BUILD/app-gcc" "$BUILD/app-gcc-g")
for name in app-mixed app-mixed-strip app-mixed-no-comment app-mixed-patched; do
    [[ -f "$BUILD/$name" ]] && ELF_FOR_HASH+=("$BUILD/$name")
done
for name in path-a path-b path-c; do
    ELF_FOR_HASH+=("$BUILD/$name/provenance.o")
done
if [[ -n "$CLANG_OBJECT" ]]; then
    ELF_FOR_HASH+=("$CLANG_OBJECT")
fi
run sha256sum "${ELF_FOR_HASH[@]}" | tee "$RESULTS/sha256.txt"

run python3 verify.py --build "$BUILD" --results "$RESULTS" \
    $([[ -n "$CLANG_OBJECT" ]] && printf '%s' '--require-clang')

printf '\nStored section tables, raw comment dumps and DWARF text under results/readelf/.\n'
printf 'The build directory is removed on exit unless KEEP_BUILD=1.\n'
