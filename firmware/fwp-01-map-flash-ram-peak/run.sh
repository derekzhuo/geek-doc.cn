#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
QEMU="${QEMU:-qemu-system-arm}"
MACHINE="${MACHINE:-lm3s6965evb}"

for name in size o0 fat; do
  echo "===== qemu $name ($MACHINE) ====="
  "$QEMU" -M "$MACHINE" -nographic -no-reboot \
    -semihosting-config enable=on,target=native \
    -kernel "build/$name/firmware.elf" 2>&1 | tee "results/qemu-$name.log"
done
