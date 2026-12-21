#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
export TZ=UTC

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
WORK="${WORK:-work}"
RESULTS="${RESULTS:-results}"
rm -rf "$WORK"
mkdir -p "$WORK" "$RESULTS"

printf '$ bash scripts/run.sh\n'
printf 'UTC date: '; date -u +%Y-%m-%dT%H:%M:%SZ
printf 'System: '; . /etc/os-release; printf '%s %s\n' "$ID" "$VERSION_ID"
gcc --version | head -n 1
ld --version | head -n 1
readelf --version | head -n 1
objcopy --version | head -n 1
python3 --version

run() {
    printf '\n$'
    printf ' %q' "$@"
    printf '\n'
    "$@"
}

fail() {
    printf 'ASSERTION FAILED: %s\n' "$*" >&2
    exit 1
}

assert_eq() {
    local actual="$1" expected="$2" label="$3"
    [ "$actual" = "$expected" ] || fail "$label (expected '$expected', got '$actual')"
    printf 'ok - %s\n' "$label"
}

assert_ne() {
    local actual="$1" unexpected="$2" label="$3"
    [ "$actual" != "$unexpected" ] || fail "$label (both are '$actual')"
    printf 'ok - %s\n' "$label"
}

build_id() {
    python3 scripts/note_walk.py --build-id-only "$1"
}

printf '\n== Parser regression tests ==\n'
run python3 scripts/test_note_walk.py

CFLAGS=(-O0 -g -Wall -Wextra)
SHA1=(-Wl,--build-id=sha1)

printf '\n== Same source, same path, repeated and one-byte changed builds ==\n'
run cp scripts/sample.c work/variant.c
run gcc "${CFLAGS[@]}" work/variant.c -o work/app-default
run gcc "${CFLAGS[@]}" work/variant.c -o work/app-rep1 "${SHA1[@]}"
run gcc "${CFLAGS[@]}" work/variant.c -o work/app-rep2 "${SHA1[@]}"
cmp -s work/app-rep1 work/app-rep2 || fail 'rep1 and rep2 are byte-identical'
printf 'ok - rep1 and rep2 are byte-identical\n'
run ./work/app-rep1
run ./work/app-rep2

run cp work/variant.c work/sample-before.c
sed "s/char marker = 'A';/char marker = 'B';/" work/sample-before.c > work/variant.c
cmp -l work/sample-before.c work/variant.c > work/source-cmp.txt || [ "$?" -eq 1 ]
cat work/source-cmp.txt
printf 'changed byte count: '
changed_count="$(wc -l < work/source-cmp.txt)"
printf '%s\n' "$changed_count"
assert_eq "$((changed_count + 0))" 1 'variant source differs in exactly one byte'
run diff -u work/sample-before.c work/variant.c || [ "$?" -eq 1 ]
run gcc "${CFLAGS[@]}" work/variant.c -o work/app-changed "${SHA1[@]}"
run ./work/app-changed

printf '\n== Linker build-id styles and disabled build-id ==\n'
for style in md5 uuid none; do
    run gcc "${CFLAGS[@]}" work/variant.c -o "work/app-${style}" "-Wl,--build-id=${style}"
done
run gcc "${CFLAGS[@]}" work/variant.c -o work/app-uuid2 -Wl,--build-id=uuid

printf '\n== Explicit IDs do not have to be content hashes ==\n'
run cp work/variant.c work/sample-after.c
run cp work/sample-before.c work/variant.c
run gcc "${CFLAGS[@]}" work/variant.c -o work/app-fixed-a -Wl,--build-id=0x0102030405060708090a0b0c0d0e0f1011121314
run cp work/sample-after.c work/variant.c
run gcc "${CFLAGS[@]}" work/variant.c -o work/app-fixed-b -Wl,--build-id=0x0102030405060708090a0b0c0d0e0f1011121314

printf '\n== Main sample: notes, note sections, segment view and raw bytes ==\n'
run readelf -nW work/app-rep1
run readelf -SW work/app-rep1
run readelf -lW work/app-rep1
run readelf -x .note.gnu.build-id work/app-rep1
run readelf -x .note.ABI-tag work/app-rep1
if command -v file >/dev/null 2>&1; then
    run file work/app-rep1 work/app-changed work/app-none
else
    printf '\nfile(1) is not installed; its optional cross-check is omitted.\n'
fi
run python3 scripts/note_walk.py --segments work/app-rep1

printf '\n== readelf -nW for build-id variants ==\n'
for name in app-default app-rep2 app-changed app-md5 app-uuid app-uuid2 app-none app-fixed-a app-fixed-b; do
    run readelf -nW "work/${name}"
done

printf '\n== ABI-tag in real system ELF files ==\n'
for system_file in /bin/true /bin/ls /lib/x86_64-linux-gnu/libc.so.6; do
    if [ -f "$system_file" ]; then
        run readelf -hW "$system_file"
        run readelf -nW "$system_file"
        run python3 scripts/note_walk.py "$system_file"
    fi
done

printf '\n== Private notes with 3-byte and 1-byte descriptors ==\n'
run gcc -c scripts/alignment-note.s -o work/alignment-note.o
run readelf -nW work/alignment-note.o
run readelf -SW work/alignment-note.o
run readelf -x .note.demo work/alignment-note.o
run python3 scripts/note_walk.py work/alignment-note.o

printf '\n== Debug file and stripped executable keep the link-time build ID ==\n'
run objcopy --only-keep-debug work/app-rep1 work/app-rep1.debug
run cp work/app-rep1 work/app-stripped
run strip --strip-all work/app-stripped
run objcopy --add-gnu-debuglink=work/app-rep1.debug work/app-stripped
run readelf -nW work/app-rep1.debug
run readelf -nW work/app-stripped
run readelf -x .gnu_debuglink work/app-stripped
run sha256sum work/app-rep1 work/app-rep1.debug work/app-stripped
if command -v gdb >/dev/null 2>&1; then
    run gdb -q -batch -ex 'file work/app-stripped' -ex 'info files'
else
    printf '\ngdb is not installed; build-ID equality is checked, debugger auto-loading is not executed.\n'
fi

printf '\n== Build relationship assertions ==\n'
rep1_id="$(build_id work/app-rep1)"
assert_eq "$(build_id work/app-rep2)" "$rep1_id" 'rep1 and rep2 Build IDs match'
assert_ne "$(build_id work/app-changed)" "$rep1_id" 'app-changed has a different Build ID'
fixed_a_id="$(build_id work/app-fixed-a)"
assert_eq "$fixed_a_id" '0102030405060708090a0b0c0d0e0f1011121314' 'app-fixed-a uses the explicit ID'
assert_eq "$(build_id work/app-fixed-b)" "$fixed_a_id" 'app-fixed-a and app-fixed-b IDs match'
assert_eq "$(build_id work/app-rep1.debug)" "$rep1_id" 'app-rep1.debug keeps the original Build ID'
assert_eq "$(build_id work/app-stripped)" "$rep1_id" 'app-stripped keeps the original Build ID'
assert_eq "$(build_id work/app-none)" '-' 'app-none has no ID in .note.gnu.build-id'

printf '\n== Build metadata summary ==\n'
names=(app-default app-rep1 app-rep2 app-changed app-md5 app-uuid app-uuid2 app-none app-fixed-a app-fixed-b app-rep1.debug app-stripped)
{
    printf 'file\tbytes\tsha256\tbuild_id\n'
    for name in "${names[@]}"; do
        id="$(build_id "work/${name}")"
        size="$(stat -c %s "work/${name}")"
        hash="$(sha256sum "work/${name}" | cut -d ' ' -f 1)"
        printf '%s\t%s\t%s\t%s\n' "$name" "$size" "$hash" "$id"
    done
} > "$RESULTS/build-matrix.tsv"
cut -f 1,2,4 "$RESULTS/build-matrix.tsv" | tee "$RESULTS/build-id-table.tsv"

printf '\nBuild-ID cache path convention for app-rep1:\n'
printf '/usr/lib/debug/.build-id/%s/%s.debug\n' "${rep1_id:0:2}" "${rep1_id:2}"

if [ "${KEEP_WORK:-1}" = "0" ]; then
    rm -rf "$WORK"
    printf '\nTemporary work directory removed.\n'
else
    printf '\nELF samples remain in %s for inspection; they are not part of the results metadata.\n' "$WORK"
fi
