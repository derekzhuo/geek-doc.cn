#!/usr/bin/env bash
# Record raw bytes from the same build/ directory. Works on macOS or Linux with xxd.
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
cd "$ROOT/build"
xxd -version 2>&1 | sed -n '1,2p'

for f in sample.elf prefix-0.elf prefix-8.elf prefix-16.elf prefix-32.elf prefix-64.elf; do
    echo
    echo "===== xxd -g 1 -l 128 ${f} ====="
    xxd -g 1 -l 128 "$f"
done
