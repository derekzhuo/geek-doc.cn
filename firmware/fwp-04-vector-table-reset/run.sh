#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
if [[ -x /usr/local/bin/arm-none-eabi-gcc ]]; then
    PATH="/usr/local/bin:$PATH"
fi

mkdir -p results

if [[ "${FWP04_LOGGED:-0}" != "1" ]]; then
    export FWP04_LOGGED=1
    set +e
    ./run.sh 2>&1 | tee results/run1.log
    rc=${PIPESTATUS[0]}
    exit "$rc"
fi

printf '$ ./run.sh\n'
printf 'date='; date +%Y-%m-%d
uname -srm
sw_vers -productVersion 2>/dev/null || true
arm-none-eabi-gcc --version | head -1
arm-none-eabi-objdump --version | head -1
qemu-system-arm --version | head -1
python3 --version
printf 'qemu_machine=lm3s6965evb cpu=cortex-m3 flash=256K ram=64K timeout=3s\n'

variants=(correct bad-sp reset-even reset-wrong no-data no-bss)

defines_for() {
    case "$1" in
        correct)     printf '%s' '-DPREFILL_RAM' ;;
        bad-sp)      printf '%s' '-DPREFILL_RAM -DBAD_SP' ;;
        reset-even)  printf '%s' '-DPREFILL_RAM -DBAD_RESET_EVEN' ;;
        reset-wrong) printf '%s' '-DPREFILL_RAM -DBAD_RESET_WRONG' ;;
        no-data)     printf '%s' '-DPREFILL_RAM -DSKIP_DATA_COPY' ;;
        no-bss)      printf '%s' '-DPREFILL_RAM -DSKIP_BSS_CLEAR' ;;
        *) return 2 ;;
    esac
}

for variant in "${variants[@]}"; do
    defines="$(defines_for "$variant")"
    build_dir="build/${variant}"
    printf '\n===== BUILD %s DEFINES=%s =====\n' "$variant" "$defines"
    if ! make --no-print-directory VARIANT="$variant" DEFINES="$defines" all disasm > "${variant}-build.tmp.log" 2>&1; then
        cat "${variant}-build.tmp.log"
        rm -f "${variant}-build.tmp.log"
        exit 1
    fi
    mv "${variant}-build.tmp.log" "results/${variant}-build.log"

    cp "${build_dir}/firmware.map" "results/${variant}.map"
    cp "${build_dir}/disassembly.txt" "results/${variant}-disassembly.txt"
    cp "${build_dir}/vectors-hexdump.txt" "results/${variant}-vectors.txt"
    cp "${build_dir}/section-headers.txt" "results/${variant}-section-headers.txt"
    cp "${build_dir}/size.txt" "results/${variant}-size.txt"
    arm-none-eabi-nm -n "${build_dir}/firmware.elf" > "results/${variant}-symbols.txt"
    if command -v arm-none-eabi-readelf >/dev/null 2>&1; then
        arm-none-eabi-readelf -l "${build_dir}/firmware.elf" > "results/${variant}-program-headers.txt"
    fi

    printf '\n===== QEMU %s =====\n' "$variant"
    if [[ "$variant" == "bad-sp" || "$variant" == "reset-even" ]]; then
        python3 run_qemu.py \
            --elf "${build_dir}/firmware.elf" \
            --log "results/${variant}-qemu.log" \
            --status "results/${variant}-status.txt" \
            --timeout 3 \
            --trace-log "results/${variant}-qemu-trace.log"
    else
        python3 run_qemu.py \
            --elf "${build_dir}/firmware.elf" \
            --log "results/${variant}-qemu.log" \
            --status "results/${variant}-status.txt" \
            --timeout 3
    fi

    printf '%s serial_lines=' "$variant"
    wc -l < "results/${variant}-qemu.log" | tr -d ' '
    grep -E '^(VECTOR|CHECK_|INIT_RESULT|DATA_|BSS_|HARDFAULT|DEFAULT_HANDLER)' \
        "results/${variant}-qemu.log" || true
done

printf '\n===== VERIFY AND SUMMARIZE =====\n'
python3 analyze.py
rm -rf build
printf '\nHOST_BUILD_DIR_CLEANED\n'
printf 'RESULT_LOG=results/run1.log\n'
