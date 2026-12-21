#!/usr/bin/env bash
# Build small C objects, inspect ordinary and thin ar archives, and compare
# archive-wide readelf output with individual members. No sample is executed.
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
SCRIPTS="$ROOT/scripts"
RESULTS="$ROOT/results"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/readelf-archive.XXXXXX")
mkdir -p "$RESULTS"
rm -f "$RESULTS"/*.txt

cleanup() {
    if [ "${KEEP_BUILD:-0}" = "1" ]; then
        echo "KEEP_BUILD=1, work directory: $WORK"
    else
        rm -rf "$WORK"
    fi
}
trap cleanup EXIT

transcript() {
    local name=$1
    shift
    {
        printf '\n$'
        printf ' %q' "$@"
        printf '\n'
    } | tee "$RESULTS/$name.txt"
    "$@" 2>&1 | tee -a "$RESULTS/$name.txt"
}

transcript_shell() {
    local name=$1
    local command_text=$2
    printf '\n$ %s\n' "$command_text" | tee "$RESULTS/$name.txt"
    bash -c "$command_text" 2>&1 | tee -a "$RESULTS/$name.txt"
}

cd "$WORK"
cp "$SCRIPTS/alpha.c" alpha.c
cp "$SCRIPTS/beta_long_name.c" beta_long_name.c

echo '===== environment ====='
transcript 00-os bash -c '. /etc/os-release; printf "%s\n" "$PRETTY_NAME"'
transcript 01-uname uname -s -m
transcript 02-gcc-version gcc --version
transcript 03-readelf-version readelf --version
transcript 04-ar-version ar --version
transcript 05-python-version python3 --version
transcript 06-date date -u '+UTC %Y-%m-%d %H:%M:%S'

echo '===== build ordinary archive ====='
transcript 10-gcc-alpha gcc -O0 -Wall -Wextra -c alpha.c -o alpha.o
transcript 11-gcc-beta gcc -O0 -Wall -Wextra -c beta_long_name.c -o beta-long-name.o
transcript 12-ar-rcs ar rcs libdemo.a alpha.o beta-long-name.o
transcript 13-sha256 sha256sum alpha.o beta-long-name.o libdemo.a
transcript 14-stat stat -c '%n size=%s bytes' alpha.o beta-long-name.o libdemo.a
transcript 15-ar-t ar t libdemo.a
transcript 16-ar-tv ar tv libdemo.a
transcript 17-readelf-archive-index readelf -c libdemo.a
transcript 18-readelf-hSW readelf -hSW libdemo.a
transcript_shell 18a-readelf-member-summary "readelf -hSW libdemo.a | grep -E '^File:|Start of section headers:|Number of section headers:|Section header string table index:'"
transcript 19-readelf-sW readelf -sW libdemo.a
transcript 20-readelf-x-comment readelf -x .comment libdemo.a
transcript 21-archive-layout python3 "$SCRIPTS/inspect_archive.py" libdemo.a

echo '===== compare one member before and after extraction ====='
printf '\n$ ar p libdemo.a alpha.o > alpha.from-ar-p.o\n' | tee "$RESULTS/22-ar-p.txt"
ar p libdemo.a alpha.o > alpha.from-ar-p.o
printf '\n$ cmp alpha.o alpha.from-ar-p.o\n' | tee -a "$RESULTS/22-ar-p.txt"
cmp alpha.o alpha.from-ar-p.o 2>&1 | tee -a "$RESULTS/22-ar-p.txt"
printf 'cmp ar_p exit=0\n' | tee -a "$RESULTS/22-ar-p.txt"
sha256sum alpha.o alpha.from-ar-p.o 2>&1 | tee -a "$RESULTS/22-ar-p.txt"
mkdir extracted
printf '\n$ (cd extracted && ar x ../libdemo.a)\n' | tee "$RESULTS/23-ar-x.txt"
(cd extracted && ar x ../libdemo.a) 2>&1 | tee -a "$RESULTS/23-ar-x.txt"
cmp alpha.o extracted/alpha.o
cmp beta-long-name.o extracted/beta-long-name.o
sha256sum extracted/alpha.o extracted/beta-long-name.o 2>&1 | tee -a "$RESULTS/23-ar-x.txt"

echo '===== probe archive(member) spelling as a readelf input ====='
set +e
transcript 24-member-selector readelf -hW 'libdemo.a(alpha.o)'
selector_rc=$?
set -e
printf 'archive_member_spelling_exit=%s\n' "$selector_rc" | tee -a "$RESULTS/24-member-selector.txt"

echo '===== two distinct members with the same basename ====='
mkdir v1 v2 duplicate-extract
cp alpha.c v1/same.c
cp beta_long_name.c v2/same.c
gcc -O0 -Wall -Wextra -c v1/same.c -o v1/same.o
gcc -O0 -Wall -Wextra -c v2/same.c -o v2/same.o
ar qc libdups.a v1/same.o
ar qc libdups.a v2/same.o
ar s libdups.a
transcript 30-dups-ar-t ar t libdups.a
transcript 31-dups-ar-tv ar tv libdups.a
transcript 32-dups-readelf-hSW readelf -hSW libdups.a
transcript_shell 32a-dups-member-summary "readelf -hSW libdups.a | grep -E '^File:|Start of section headers:|Number of section headers:|Section header string table index:'"
transcript 33-dups-layout python3 "$SCRIPTS/inspect_archive.py" libdups.a

mkdir first second
printf '\n$ (cd first && ar xN 1 ../libdups.a same.o)\n' | tee "$RESULTS/34-dups-ar-xN.txt"
(cd first && ar xN 1 ../libdups.a same.o) 2>&1 | tee -a "$RESULTS/34-dups-ar-xN.txt"
printf '\n$ (cd second && ar xN 2 ../libdups.a same.o)\n' | tee -a "$RESULTS/34-dups-ar-xN.txt"
(cd second && ar xN 2 ../libdups.a same.o) 2>&1 | tee -a "$RESULTS/34-dups-ar-xN.txt"
sha256sum v1/same.o v2/same.o first/same.o second/same.o 2>&1 | tee -a "$RESULTS/34-dups-ar-xN.txt"
cmp v1/same.o first/same.o
cmp v2/same.o second/same.o
printf 'ordinal_cmp exit=0 for both members\n' | tee -a "$RESULTS/34-dups-ar-xN.txt"
transcript_shell 35-dups-first-symbols "readelf -sW first/same.o | grep -E 'alpha_(value|add)|beta_(value|scale)'"
transcript_shell 36-dups-second-symbols "readelf -sW second/same.o | grep -E 'alpha_(value|add)|beta_(value|scale)'"

printf '\n$ (cd duplicate-extract && ar x ../libdups.a)\n' | tee "$RESULTS/37-dups-ar-x.txt"
(cd duplicate-extract && ar x ../libdups.a) 2>&1 | tee -a "$RESULTS/37-dups-ar-x.txt"
sha256sum duplicate-extract/same.o first/same.o second/same.o 2>&1 | tee -a "$RESULTS/37-dups-ar-x.txt"

echo '===== GNU thin archive and external member dependency ====='
mkdir thin-obj
cp alpha.o thin-obj/alpha.o
cp beta-long-name.o thin-obj/beta-long-name.o
transcript 40-thin-ar-rcsT ar rcsT libthin.a thin-obj/alpha.o thin-obj/beta-long-name.o
transcript 41-thin-stat stat -c '%n size=%s bytes' libdemo.a libthin.a
transcript 42-thin-ar-t ar t libthin.a
transcript 43-thin-ar-tv ar tv libthin.a
transcript 44-thin-readelf-hSW readelf -hSW libthin.a
transcript 45-thin-layout python3 "$SCRIPTS/inspect_archive.py" libthin.a

mv thin-obj thin-obj.away
set +e
transcript 46-thin-missing-member readelf -hSW libthin.a
thin_missing_rc=$?
set -e
printf 'thin_missing_member_exit=%s\n' "$thin_missing_rc" | tee -a "$RESULTS/46-thin-missing-member.txt"
mv thin-obj.away thin-obj

echo '===== all requested experiments finished ====='
