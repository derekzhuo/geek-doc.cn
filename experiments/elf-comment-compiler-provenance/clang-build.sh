#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"
mkdir -p .clang-input

printf 'Clang object build phase\n'
printf 'Date (UTC): '
date -u '+%Y-%m-%d %H:%M:%S'
printf 'System: '
uname -srm
. /etc/os-release
printf 'Userland: %s %s\n' "$ID" "$VERSION_ID"
clang --version | head -n 3

printf '\n$ clang -fno-pic -fno-pie -O0 -g2 -fdebug-prefix-map=$PWD=/virtual/clang-build -c provenance.c -o .clang-input/clang-prebuilt.o\n'
clang -fno-pic -fno-pie -O0 -g2 \
    "-fdebug-prefix-map=$PWD=/virtual/clang-build" \
    -c provenance.c -o .clang-input/clang-prebuilt.o
