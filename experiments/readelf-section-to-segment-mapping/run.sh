#!/usr/bin/env bash
set -euo pipefail

CC="${CC:-gcc}"
READELF="${READELF:-readelf}"
PYTHON="${PYTHON:-python3}"
source_dir="$(cd "$(dirname "$0")" && pwd)"
build_dir="$(mktemp -d "${TMPDIR:-/tmp}/readelf-section-map.XXXXXX")"
trap 'rm -rf "$build_dir"' EXIT

cp "$source_dir/mapping_demo.c" "$source_dir/verify_mapping.py" "$build_dir/"
cd "$build_dir"

printf '== environment ==\n'
printf 'date_utc='; date -u '+%Y-%m-%dT%H:%M:%SZ'
printf 'kernel='; uname -srm
"$CC" --version | /usr/bin/head -1
"$READELF" --version | /usr/bin/head -1
"$PYTHON" --version

printf '\n== build and run ==\n'
printf '$ %s -g -O0 -Wall -Wextra -fno-pie -no-pie mapping_demo.c -o mapping_demo\n' "$CC"
"$CC" -g -O0 -Wall -Wextra -fno-pie -no-pie mapping_demo.c -o mapping_demo
printf '$ ./mapping_demo\n'
./mapping_demo
printf '$ sha256sum mapping_demo\n'
sha256sum mapping_demo

printf '\n$ readelf -hW mapping_demo\n'
"$READELF" -hW mapping_demo
printf '\n$ readelf -SW mapping_demo\n'
"$READELF" -SW mapping_demo
printf '\n$ readelf -lW mapping_demo\n'
"$READELF" -lW mapping_demo
printf '\n$ %s verify_mapping.py mapping_demo --readelf %s\n' "$PYTHON" "$READELF"
"$PYTHON" verify_mapping.py mapping_demo --readelf "$READELF"
