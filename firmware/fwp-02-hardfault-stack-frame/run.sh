#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

if [[ -x /usr/local/bin/arm-none-eabi-gcc ]]; then
    export PATH="/usr/local/bin:$PATH"
fi

QEMU_BIN="${QEMU_BIN:-qemu-system-arm}"
MACHINE="${MACHINE:-lm3s6965evb}"
VARIANTS=(udf-forced usage-psp mpu-handler)

mkdir -p build results

main() {
    echo '$ ./run.sh'
    echo "DATE=$(date +%Y-%m-%d)"
    echo "HOST=$(uname -srm)"
    if command -v sw_vers >/dev/null 2>&1; then
        echo "MACOS_PRODUCT_VERSION=$(sw_vers -productVersion)"
    fi
    arm-none-eabi-gcc --version | head -1
    arm-none-eabi-objdump --version | head -1
    "$QEMU_BIN" --version | head -1
    python3 --version

    make clean >/dev/null
    make all

    for variant in "${VARIANTS[@]}"; do
        echo
        echo "===== RUN ${variant} ====="
        python3 scripts/qemu_run.py \
            --qemu "$QEMU_BIN" \
            --machine "$MACHINE" \
            --timeout 8 \
            "build/${variant}.elf" \
            | tee "build/qemu-${variant}.log"

        echo "----- SYMBOLIZE ${variant} -----"
        python3 scripts/symbolize.py \
            --elf "build/${variant}.elf" \
            --log "build/qemu-${variant}.log"
    done

    make disasm
    echo
    echo "RUN_ALL_DONE"
}

main 2>&1 | tee results/run1.log
