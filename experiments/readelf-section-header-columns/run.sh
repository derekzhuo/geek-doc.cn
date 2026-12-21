#!/usr/bin/env bash
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
RESULTS="$ROOT/results"
WORK=$(mktemp -d)
mkdir -p "$RESULTS"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"
cp "$ROOT/section-columns.c" "$ROOT/inspect_sections.py" .
export LC_ALL=C

main() {
    echo '===== environment ====='
    date -u '+UTC %Y-%m-%d %H:%M:%S'
    uname -s -m
    gcc --version | sed -n '1p'
    readelf --version | sed -n '1p'
    ld --version | sed -n '1p'
    python3 --version

    echo
    echo '===== build and sample execution ====='
    echo '$ gcc -O0 -Wall -Wextra -fno-pie -no-pie -Wl,--build-id=none section-columns.c -o section-columns'
    gcc -O0 -Wall -Wextra -fno-pie -no-pie -Wl,--build-id=none \
        section-columns.c -o section-columns
    echo "gcc_exit_code=$?"
    echo '$ ./section-columns'
    set +e
    ./section-columns
    run_rc=$?
    set -e
    echo "sample_exit_code=$run_rc"
    if [ "$run_rc" -ne 0 ]; then
        exit "$run_rc"
    fi
    stat -c 'file_size=%s bytes' section-columns
    sha256sum section-columns

    echo
    echo '===== readelf -hW section table location ====='
    echo '$ readelf -hW section-columns'
    readelf -hW section-columns
    echo "readelf_h_exit_code=$?"

    echo
    echo '===== readelf -SW complete section table ====='
    echo '$ readelf -SW section-columns'
    readelf -SW section-columns
    echo "readelf_S_exit_code=$?"

    echo
    echo '===== selected raw section rows ====='
    echo '$ readelf -SW section-columns | grep -E "\.text |\.symtab |\.rela\.plt "'
    set +e
    readelf -SW section-columns | grep -E '\.text |\.symtab |\.rela\.plt '
    pipe_status=("${PIPESTATUS[@]}")
    readelf_rc=${pipe_status[0]}
    grep_rc=${pipe_status[1]}
    set -e
    echo "readelf_rc=$readelf_rc grep_rc=$grep_rc"
    if [ "$readelf_rc" -ne 0 ] || [ "$grep_rc" -ne 0 ]; then
        exit 1
    fi

    echo
    echo '===== readelf -sW symbol tables ====='
    echo '$ readelf -sW section-columns'
    readelf -sW section-columns
    echo "readelf_s_exit_code=$?"

    echo
    echo '===== readelf -rW relocations ====='
    echo '$ readelf -rW section-columns'
    readelf -rW section-columns
    echo "readelf_r_exit_code=$?"

    echo
    echo '===== readelf -lW program headers for boundary comparison ====='
    echo '$ readelf -lW section-columns'
    readelf -lW section-columns
    echo "readelf_l_exit_code=$?"

    echo
    echo '===== independent ELF64 section-field reconciliation ====='
    echo '$ python3 inspect_sections.py section-columns'
    python3 inspect_sections.py section-columns
    echo "inspect_sections_exit_code=$?"

    echo
    echo '===== all requested inspections finished ====='
}

main 2>&1 | tee "$RESULTS/run1.log"
