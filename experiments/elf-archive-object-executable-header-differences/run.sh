#!/usr/bin/env bash
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
RESULTS="$ROOT/results"
WORK=$(mktemp -d)
mkdir -p "$RESULTS"
if [ "${KEEP_BUILD:-0}" = "1" ]; then
    echo "build directory retained at exit: $WORK"
else
    trap 'rm -rf "$WORK"' EXIT
fi
cd "$WORK"
cp "$ROOT/sample.c" .

export LC_ALL=C
file_type() {
    if command -v file >/dev/null 2>&1; then
        file "$@"
    else
        echo "file=not-installed; skipped: $*"
    fi
}
CFLAGS=(-O0 -Wall -Wextra)
LDFLAGS=(-Wl,--build-id=none)

echo '===== environment ====='
date -u '+UTC %Y-%m-%d %H:%M:%S'
uname -s -m
gcc --version | sed -n '1p'
readelf --version | sed -n '1p'
ar --version | sed -n '1p'
if command -v file >/dev/null 2>&1; then
    file --version 2>&1 | sed -n '1p'
else
    echo 'file=not-installed'
fi

echo
echo '===== build from sample.c ====='
echo '$ gcc -O0 -Wall -Wextra -fPIE -c sample.c -o sample.o'
gcc "${CFLAGS[@]}" -fPIE -c sample.c -o sample.o
echo '$ ar rcs libsample.a sample.o'
ar rcs libsample.a sample.o
echo '$ mkdir member && (cd member && ar x ../libsample.a)'
mkdir member
(cd member && ar x ../libsample.a)
echo '$ gcc -O0 -Wall -Wextra -fPIC -c sample.c -o sample.pic.o'
gcc "${CFLAGS[@]}" -fPIC -c sample.c -o sample.pic.o
echo '$ gcc -pie -Wl,--build-id=none sample.o -o sample.pie'
gcc -pie "${LDFLAGS[@]}" sample.o -o sample.pie
echo '$ gcc -shared -Wl,--build-id=none sample.pic.o -o libsample.so'
gcc -shared "${LDFLAGS[@]}" sample.pic.o -o libsample.so
echo '$ ar t libsample.a'
ar t libsample.a
echo '$ cmp sample.o member/sample.o'
if cmp sample.o member/sample.o; then
    echo 'archive_member_identical=yes'
else
    echo 'archive_member_identical=no'
    exit 1
fi

echo
echo '===== file types, sizes and hashes before core ====='
for f in sample.o libsample.a member/sample.o sample.pic.o sample.pie libsample.so; do
    file_type "$f"
    stat -c "$f size=%s bytes" "$f"
    sha256sum "$f"
done

inspect_header() {
    local f=$1
    echo
    echo "===== readelf -hW $f ====="
    echo "\$ readelf -hW $f"
    readelf -hW "$f"
}

inspect_header libsample.a
inspect_header sample.o
inspect_header member/sample.o
inspect_header sample.pie
inspect_header libsample.so

echo
echo '===== real core dump attempt ====='
echo "kernel.core_pattern=$(cat /proc/sys/kernel/core_pattern)"
echo "ulimit -c before=$(ulimit -c)"
ulimit -c unlimited || echo 'ulimit -c unlimited refused'
echo "ulimit -c after=$(ulimit -c)"
echo '$ ./sample.pie crash'
set +e
./sample.pie crash >/dev/null 2>&1
crash_rc=$?
set -e
echo "crash_exit=$crash_rc (139 means 128 + SIGSEGV)"
CORE_SAMPLE=''
while IFS= read -r f; do
    [ -n "$f" ] || continue
    CORE_SAMPLE=$f
    break
done < <(find . -maxdepth 1 -type f -name 'core*' -print | sort)

if [ -z "$CORE_SAMPLE" ] && command -v gdb >/dev/null 2>&1; then
    echo 'no core after SIGSEGV; gdb is available, trying gcore after the crash stop'
    gdb -q -batch \
        -ex run \
        -ex "gcore $WORK/core.gdb" \
        --args ./sample.pie crash 2>&1 || true
    if [ -f core.gdb ]; then
        CORE_SAMPLE=core.gdb
    fi
fi

if [ -n "$CORE_SAMPLE" ]; then
    echo "core_sample=$CORE_SAMPLE"
    file_type "$CORE_SAMPLE"
    stat -c "$CORE_SAMPLE size=%s bytes" "$CORE_SAMPLE"
    sha256sum "$CORE_SAMPLE"
    inspect_header "$CORE_SAMPLE"
else
    echo 'CORE_UNAVAILABLE: no core file was produced and no usable gdb fallback was available'
    echo 'No synthetic core is substituted in this experiment.'
fi

echo
echo '===== header matrix parsed from readelf -hW ====='
SUMMARY="$RESULTS/header-summary.tsv"
{
    printf 'sample\ttype\tentry\tphoff\tphentsize\tphnum\tshoff\tshentsize\ts hnum\tshstrndx\n' | tr -d ' '
    for row in \
        'sample.o|sample.o' \
        'ar-member:sample.o|member/sample.o' \
        'sample.pie|sample.pie' \
        'libsample.so|libsample.so'; do
        label=${row%%|*}
        file=${row#*|}
        readelf -hW "$file" | awk -F: -v sample="$label" '
            /Type:/ {type=$2; gsub(/^[ \t]+/, "", type); split(type, a, / /); type=a[1]}
            /Entry point address:/ {entry=$2; gsub(/^[ \t]+/, "", entry); split(entry, a, / /); entry=a[1]}
            /Start of program headers:/ {phoff=$2; gsub(/^[ \t]+/, "", phoff); split(phoff, a, / /); phoff=a[1]}
            /Size of program headers:/ {phentsize=$2; gsub(/^[ \t]+/, "", phentsize); split(phentsize, a, / /); phentsize=a[1]}
            /Number of program headers:/ {phnum=$2; gsub(/^[ \t]+/, "", phnum); split(phnum, a, / /); phnum=a[1]}
            /Start of section headers:/ {shoff=$2; gsub(/^[ \t]+/, "", shoff); split(shoff, a, / /); shoff=a[1]}
            /Size of section headers:/ {shentsize=$2; gsub(/^[ \t]+/, "", shentsize); split(shentsize, a, / /); shentsize=a[1]}
            /Number of section headers:/ {shnum=$2; gsub(/^[ \t]+/, "", shnum); split(shnum, a, / /); shnum=a[1]}
            /Section header string table index:/ {shstrndx=$2; gsub(/^[ \t]+/, "", shstrndx); split(shstrndx, a, / /); shstrndx=a[1]}
            END {
                printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", \
                    sample, type, entry, phoff, phentsize, phnum, shoff, shentsize, shnum, shstrndx
            }'
    done
    if [ -n "$CORE_SAMPLE" ]; then
        readelf -hW "$CORE_SAMPLE" | awk -F: -v sample="core:$CORE_SAMPLE" '
            /Type:/ {type=$2; gsub(/^[ \t]+/, "", type); split(type, a, / /); type=a[1]}
            /Entry point address:/ {entry=$2; gsub(/^[ \t]+/, "", entry); split(entry, a, / /); entry=a[1]}
            /Start of program headers:/ {phoff=$2; gsub(/^[ \t]+/, "", phoff); split(phoff, a, / /); phoff=a[1]}
            /Size of program headers:/ {phentsize=$2; gsub(/^[ \t]+/, "", phentsize); split(phentsize, a, / /); phentsize=a[1]}
            /Number of program headers:/ {phnum=$2; gsub(/^[ \t]+/, "", phnum); split(phnum, a, / /); phnum=a[1]}
            /Start of section headers:/ {shoff=$2; gsub(/^[ \t]+/, "", shoff); split(shoff, a, / /); shoff=a[1]}
            /Size of section headers:/ {shentsize=$2; gsub(/^[ \t]+/, "", shentsize); split(shentsize, a, / /); shentsize=a[1]}
            /Number of section headers:/ {shnum=$2; gsub(/^[ \t]+/, "", shnum); split(shnum, a, / /); shnum=a[1]}
            /Section header string table index:/ {shstrndx=$2; gsub(/^[ \t]+/, "", shstrndx); split(shstrndx, a, / /); shstrndx=a[1]}
            END {
                printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", \
                    sample, type, entry, phoff, phentsize, phnum, shoff, shentsize, shnum, shstrndx
            }'
    else
        printf 'core\tUNAVAILABLE\t-\t-\t-\t-\t-\t-\t-\t-\n'
    fi
} | tee "$SUMMARY"

echo
echo '===== all requested inspections finished ====='
