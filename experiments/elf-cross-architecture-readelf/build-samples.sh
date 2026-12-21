#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p results

DATE=${DATE:-2026-12-21}
echo "===== environment ====="
echo "date=$DATE"
uname -s -m
for tool in gcc readelf aarch64-linux-gnu-gcc aarch64-linux-gnu-readelf \
            arm-linux-gnueabihf-gcc arm-linux-gnueabihf-readelf \
            riscv64-linux-gnu-gcc riscv64-linux-gnu-readelf; do
    printf '%-34s' "$tool"
    "$tool" --version | head -n 1
done

build_one() {
    local arch=$1 cc=$2 host_readelf=$3 target_readelf=$4
    echo
    echo "===== build $arch ====="
    echo "\$ $cc -O0 -g0 -fPIC -c reloc-demo.c -o $arch.o"
    "$cc" -O0 -g0 -fPIC -c reloc-demo.c -o "$arch.o"
    sha256sum "$arch.o"

    echo "--- $arch: ELF header summary (host readelf) ---"
    readelf -hW "$arch.o" | grep -E 'Class:|Data:|Type:|Machine:|Flags:|Number of section headers:'

    echo "--- $arch: relocations (host readelf) ---"
    readelf -rW "$arch.o"

    echo "--- $arch: architecture attributes / notes (host readelf -A) ---"
    readelf -A "$arch.o" || true

    for option in h r A; do
        readelf "-$option" -W "$arch.o" > "results/host-$arch-$option.txt" 2>&1 || true
        "$target_readelf" "-$option" -W "$arch.o" > "results/target-$arch-$option.txt" 2>&1 || true
        if cmp -s "results/host-$arch-$option.txt" "results/target-$arch-$option.txt"; then
            echo "compare -$option: host and $target_readelf output IDENTICAL"
        else
            echo "compare -$option: DIFFERENT"
            diff -u "results/host-$arch-$option.txt" "results/target-$arch-$option.txt" | head -40 || true
        fi
    done

    echo "--- $arch: numeric e_flags and relocation types ---"
    python3 inspect_elf.py "$arch.o"
}

build_one x86_64 gcc readelf readelf
build_one aarch64 aarch64-linux-gnu-gcc readelf aarch64-linux-gnu-readelf
build_one arm arm-linux-gnueabihf-gcc readelf arm-linux-gnueabihf-readelf
build_one riscv64 riscv64-linux-gnu-gcc readelf riscv64-linux-gnu-readelf

echo
echo "===== AArch64 BTI GNU property sample ====="
echo '$ aarch64-linux-gnu-gcc -O0 -g0 -fPIC -mbranch-protection=bti -c reloc-demo.c -o aarch64-bti.o'
aarch64-linux-gnu-gcc -O0 -g0 -fPIC -mbranch-protection=bti -c reloc-demo.c -o aarch64-bti.o
readelf -hW aarch64-bti.o | grep -E 'Machine:|Flags:'
readelf -nW aarch64-bti.o
readelf -A aarch64-bti.o || true

echo
echo "===== RISC-V soft-float ABI variant ====="
echo '$ riscv64-linux-gnu-gcc -O0 -g0 -fPIC -march=rv64imac -mabi=lp64 -c reloc-demo.c -o riscv64-lp64.o'
if riscv64-linux-gnu-gcc -O0 -g0 -fPIC -march=rv64imac -mabi=lp64 \
        -c reloc-demo.c -o riscv64-lp64.o; then
    readelf -hW riscv64-lp64.o | grep -E 'Machine:|Flags:'
    readelf -A riscv64-lp64.o || true
    python3 inspect_elf.py riscv64-lp64.o | head -3
else
    echo "soft-float variant unavailable in this toolchain; skipped"
fi

echo
echo "===== file identification ====="
file x86_64.o aarch64.o arm.o riscv64.o aarch64-bti.o riscv64-lp64.o 2>/dev/null || true

echo
echo "===== boundary ====="
echo "All samples were only compiled and read with readelf/python; none was executed on a target machine."
