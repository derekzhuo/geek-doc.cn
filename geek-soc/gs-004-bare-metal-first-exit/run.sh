#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
QEMU="${QEMU:-${HOME}/Project/geek-soc/work/qemu-11.1.2/build/qemu-system-riscv64}"

make -C "${SCRIPT_DIR}" firmware EXIT_CODE=66 FINISH_STATUS=0x5555
python3 "${SCRIPT_DIR}/qtest_exit.py" \
    --qemu "${QEMU}" \
    --firmware "${SCRIPT_DIR}/build/firmware.bin" \
    --expected-code 66 --expected-status 0x5555 "$@"

make -B -C "${SCRIPT_DIR}" firmware EXIT_CODE=3 FINISH_STATUS=0x3333
python3 "${SCRIPT_DIR}/qtest_exit.py" \
    --qemu "${QEMU}" \
    --firmware "${SCRIPT_DIR}/build/firmware.bin" \
    --expected-code 3 --expected-status 0x3333 "$@"
