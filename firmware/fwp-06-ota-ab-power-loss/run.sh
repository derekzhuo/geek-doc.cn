#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
if [[ -x /usr/local/bin/arm-none-eabi-gcc ]]; then
    PATH="/usr/local/bin:$PATH"
fi

QEMU_BIN="${QEMU_BIN:-qemu-system-arm}"
export QEMU_BIN

mkdir -p build results/scenarios

main() {
    printf '$ ./run.sh\n'
    printf 'DATE=%s\n' "$(date +%Y-%m-%d)"
    printf 'HOST=%s\n' "$(uname -srm)"
    if command -v sw_vers >/dev/null 2>&1; then
        printf 'MACOS_PRODUCT_VERSION=%s\n' "$(sw_vers -productVersion)"
    fi
    arm-none-eabi-gcc --version | head -1
    "$QEMU_BIN" --version | head -1
    python3 --version
    printf 'QEMU_MACHINE=lm3s6965evb CORTEX_M3 IMAGE_LEN=256 CHUNK=64 MAX_ATTEMPTS=2\n'

    make clean >/dev/null
    make all
    make disasm
    python3 scripts/make_package.py build/ota-v2.bin

    python3 scripts/ota_harness.py \
        --qemu "$QEMU_BIN" \
        --elf build/ota-boot.elf \
        --package build/ota-v2.bin \
        --results results

    printf '\nRUN_ALL_DONE\n'
}

main 2>&1 | tee results/run1.log
