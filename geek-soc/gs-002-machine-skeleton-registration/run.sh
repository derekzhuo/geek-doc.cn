#!/usr/bin/env bash
set -euo pipefail

QEMU="${QEMU:-${HOME}/Project/geek-soc/work/qemu-11.1.2/build/qemu-system-riscv64}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

exec python3 "${SCRIPT_DIR}/qtest_smoke.py" --qemu "${QEMU}" "$@"
