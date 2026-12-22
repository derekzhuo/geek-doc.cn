#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p results

BIN="ma_chunk_header_probe"
trap 'rm -f "$BIN"' EXIT

make clean >/dev/null 2>&1 || true
make >/dev/null

{
  printf 'RUN utc=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf 'ENV os="%s" arch=%s kernel=%s page=%s\n' \
    "$(. /etc/os-release && printf '%s' "$PRETTY_NAME")" \
    "$(uname -m)" "$(uname -r)" "$(getconf PAGESIZE)"
  printf 'ENV gcc=%s glibc_package=%s\n' \
    "$(gcc -dumpfullversion)" \
    "$(ldd --version | head -n 1 | sed -E 's/^ldd \(.*\) //')"
  printf 'BUILD cc=gcc flags="-O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE"\n'
} | tee results/run1.log

set -o pipefail
./"$BIN" 2>&1 | tee -a results/run1.log
