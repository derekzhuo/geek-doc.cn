#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
QEMU="${QEMU:-${HOME}/Project/geek-soc/work/qemu-11.1.2/build/qemu-system-riscv64}"

make -C "${SCRIPT_DIR}" firmware

python3 "${SCRIPT_DIR}/qtest_boot.py" \
    --qemu "${QEMU}" \
    --firmware "${SCRIPT_DIR}/build/firmware.bin" \
    --expected-entry 0x80000000 "$@"

python3 "${SCRIPT_DIR}/qtest_boot.py" \
    --qemu "${QEMU}" \
    --firmware "${SCRIPT_DIR}/build/firmware-elf.elf" \
    --expected-entry 0x80000100 "$@"

python3 "${SCRIPT_DIR}/qtest_boot.py" \
    --qemu "${QEMU}" \
    --bios-none \
    --expected-entry 0x80000000 "$@"
