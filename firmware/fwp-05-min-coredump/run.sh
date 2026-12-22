#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

if [[ -x /usr/local/bin/arm-none-eabi-gcc ]]; then
    export PATH="/usr/local/bin:$PATH"
fi

QEMU_BIN="${QEMU_BIN:-qemu-system-arm}"
MACHINE="${MACHINE:-lm3s6965evb}"
VARIANTS=(stack128-ram0 stack256-ram0 stack128-ram64)

mkdir -p build results/dumps

main() {
    echo '$ ./run.sh'
    echo "DATE=$(date +%Y-%m-%d)"
    echo "HOST=$(uname -srm)"
    if command -v sw_vers >/dev/null 2>&1; then
        echo "MACOS_PRODUCT_VERSION=$(sw_vers -productVersion)"
    fi
    arm-none-eabi-gcc --version | head -1
    arm-none-eabi-addr2line --version | head -1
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

        echo "----- PARSE ${variant} -----"
        python3 coredump_parse.py \
            --log "build/qemu-${variant}.log" \
            --elf "build/${variant}.elf" \
            --out "results/dumps/${variant}.bin" \
            --json "results/parse-${variant}.json"
    done

    echo
    echo "===== NEGATIVE TESTS ====="
    python3 scripts/negative_test.py \
        --parser coredump_parse.py \
        --dump results/dumps/stack128-ram64.bin \
        --elf build/stack128-ram64.elf

    echo
    echo "===== SIZE SUMMARY ====="
    python3 scripts/summarize_sizes.py results/parse-*.json | tee results/sizes.txt

    make disasm
    echo
    echo "RUN_ALL_DONE"
}

main 2>&1 | tee results/run1.log
