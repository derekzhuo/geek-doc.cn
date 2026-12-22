#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
if [[ -x /usr/local/bin/arm-none-eabi-gcc ]]; then
    PATH="/usr/local/bin:$PATH"
fi

NORMAL_WORDS="${NORMAL_WORDS:-256}"
NEAR_WORDS="${NEAR_WORDS:-968}"
OVERFLOW_WORDS="${OVERFLOW_WORDS:-1020}"

mkdir -p results
printf '$ ./run.sh\n'
printf 'date='; date +%Y-%m-%d
uname -srm
sw_vers -productVersion 2>/dev/null || true
arm-none-eabi-gcc --version | head -1
arm-none-eabi-objdump --version | head -1
qemu-system-arm --version | head -1
python3 --version
printf 'qemu_machine=lm3s6965evb cpu=cortex-m3 stack_bytes=4096\n'

for item in "normal:${NORMAL_WORDS}" "near:${NEAR_WORDS}" "overflow:${OVERFLOW_WORDS}"; do
    mode="${item%%:*}"
    words="${item##*:}"
    printf '\n===== BUILD %s WORDS=%s =====\n' "$mode" "$words"
    make --no-print-directory MODE="$mode" WORDS="$words" clean
    make --no-print-directory MODE="$mode" WORDS="$words" all size
    make --no-print-directory MODE="$mode" WORDS="$words" disasm

    if [[ -f main.su ]]; then
        mv main.su "build/${mode}/main.su"
    elif [[ -f src/main.su ]]; then
        mv src/main.su "build/${mode}/main.su"
    fi
    cp "build/${mode}/main.su" "results/${mode}.su"
    cp "build/${mode}/disassembly.txt" "results/${mode}-disassembly.txt"
    cp "build/${mode}/firmware.map" "results/${mode}.map"
    arm-none-eabi-nm -n "build/${mode}/firmware.elf" > "results/${mode}-symbols.txt"

    printf '\n===== QEMU %s =====\n' "$mode"
    python3 run_qemu.py \
        --elf "build/${mode}/firmware.elf" \
        --log "results/${mode}-qemu.log" \
        --timeout 8

    printf '\n===== LINK SYMBOLS %s =====\n' "$mode"
    grep -E '(_stack_start|_stack_end|_guard_start|_guard_end|_sbss|_ebss)$' \
        "results/${mode}-symbols.txt" || true
done

printf '\n===== STACK USAGE SUMMARY =====\n'
python3 analyze.py
rm -rf build
printf '\nHOST_BUILD_DIR_CLEANED\n'
printf 'RESULT_LOG=results/run1.log\n'
