#!/usr/bin/env bash
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
RESULTS="$ROOT/results"
WORK=$(mktemp -d)
mkdir -p "$RESULTS"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"
cp "$ROOT/section-types-flags.c" "$ROOT/inspect_sections.py" .
export LC_ALL=C

main() {
    echo '$ bash run.sh'
    echo '===== environment ====='
    date -u '+UTC %Y-%m-%d %H:%M:%S'
    uname -s -m
    gcc --version | sed -n '1p'
    readelf --version | sed -n '1p'
    size --version | sed -n '1p'
    objdump --version | sed -n '1p'
    ld --version | sed -n '1p'
    python3 --version

    echo
    echo '===== build and execution ====='
    echo '$ gcc -O0 -Wall -Wextra section-types-flags.c -o section-types-flags'
    gcc -O0 -Wall -Wextra section-types-flags.c -o section-types-flags
    echo "gcc_exit_code=$?"
    echo '$ ./section-types-flags'
    ./section-types-flags
    echo "sample_exit_code=$?"
    stat -c 'file_size=%s bytes' section-types-flags
    sha256sum section-types-flags

    echo
    echo '===== size default Berkeley format ====='
    echo '$ size section-types-flags'
    size section-types-flags

    echo
    echo '===== size -A SysV format ====='
    echo '$ size -A section-types-flags'
    size -A section-types-flags

    echo
    echo '===== readelf -SW complete section table ====='
    echo '$ readelf -SW section-types-flags'
    readelf -SW section-types-flags

    echo
    echo '===== selected raw section rows ====='
    echo '$ readelf -SW section-types-flags | grep -E "\.(text|rodata|data|bss|symtab|strtab|shstrtab|dynsym|dynstr|rela\.dyn|rela\.plt|dynamic) "'
    readelf -SW section-types-flags | grep -E '\.(text|rodata|data|bss|symtab|strtab|shstrtab|dynsym|dynstr|rela\.dyn|rela\.plt|dynamic) '

    echo
    echo '===== readelf -lW program headers and section-to-segment mapping ====='
    echo '$ readelf -lW section-types-flags'
    readelf -lW section-types-flags

    echo
    echo '===== readelf -dW dynamic metadata ====='
    echo '$ readelf -dW section-types-flags'
    readelf -dW section-types-flags

    echo
    echo '===== nm: source object addresses and sizes ====='
    echo '$ nm -S section-types-flags | grep -E " (increment|ro_constant|initialized_data|large_bss)$"'
    nm -S section-types-flags | grep -E ' (increment|ro_constant|initialized_data|large_bss)$'

    echo
    echo '===== objdump: increment belongs to .text ====='
    echo '$ objdump -d -j .text --disassemble=increment section-types-flags'
    objdump -d -j .text --disassemble=increment section-types-flags

    echo
    echo '===== objdump: .rodata and .data bytes ====='
    echo '$ objdump -s -j .rodata -j .data section-types-flags'
    objdump -s -j .rodata -j .data section-types-flags

    echo
    echo '===== independent ELF64 section and LOAD reconciliation ====='
    echo '$ python3 inspect_sections.py section-types-flags'
    python3 inspect_sections.py section-types-flags

    echo
    echo '===== all requested inspections finished ====='
}

main 2>&1 | tee "$RESULTS/run1.log"
