#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

printf '===== environment =====\n'
printf 'date_utc='; date -u '+%Y-%m-%dT%H:%M:%SZ'
printf 'uname='; uname -srm
gcc --version | head -n 1
ld --version | head -n 1
readelf --version | head -n 1
nm --version | head -n 1

printf '\n===== build commands =====\n'
printf 'CC=gcc CFLAGS="-O0 -Wall -Wextra"\n'
set -x
gcc -O0 -Wall -Wextra -fPIC -shared -Wl,-soname,libsample.so \
  sample.c -o libsample.so
gcc -O0 -Wall -Wextra -fno-pie -no-pie \
  main.c ./libsample.so -o no-pie
gcc -O0 -Wall -Wextra -fPIE -pie \
  main.c ./libsample.so -o pie
set +x

printf '\n===== file sizes =====\n'
wc -c no-pie pie libsample.so

printf '\n===== static inspection =====\n'
python3 inspect_elf.py
