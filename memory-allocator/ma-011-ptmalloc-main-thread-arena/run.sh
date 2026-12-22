#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p results
: > results/run1.log

{
    printf '$ bash run.sh\n'
    printf 'date_utc=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'kernel=%s\n' "$(uname -srm)"
    if [ -r /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        printf 'os=%s\n' "${PRETTY_NAME:-unknown}"
    fi
    if [ -f /.dockerenv ]; then
        printf 'container=docker\n'
    else
        printf 'container=not_detected\n'
    fi
    printf 'gcc_version=%s\n' "$(gcc --version | head -n 1)"
    printf 'glibc_version=%s\n' "$(ldd --version | head -n 1)"
    printf 'page_size_bytes=%s\n' "$(getconf PAGESIZE)"
    printf 'nproc_online=%s\n' "$(getconf _NPROCESSORS_ONLN)"
    if command -v dpkg-query >/dev/null 2>&1; then
        dpkg-query -W -f='${Package}=${Version}\n' libc6 libc6-dev gcc-13 2>/dev/null || true
    fi

    # Remove an old executable as well; a failed rebuild must not leave it runnable.
    rm -f ma_ptmalloc_arena
    make
    test -x ./ma_ptmalloc_arena

    env -u MALLOC_ARENA_MAX ./ma_ptmalloc_arena default \
        results/default-maps.txt results/default-malloc-info.xml
    MALLOC_ARENA_MAX=4 ./ma_ptmalloc_arena arena_max4 \
        results/arena_max4-maps.txt results/arena_max4-malloc-info.xml
} 2>&1 | tee results/run1.log

awk -f parse_malloc_stats.awk results/run1.log > results/arena-rounds.csv
awk -f summarize_arena_rounds.awk results/arena-rounds.csv > results/arena-summary.csv
printf '\nARENA_SUMMARY mode,round,phase,label,threads,count,non_main,system_sum,in_use_sum\n' | tee -a results/run1.log
awk -F, 'NR > 1 { printf "ARENA_SUMMARY %s,%s,%s,%s,%s,%s,%s,%s,%s\n", $1,$2,$3,$4,$5,$6,$7,$8,$9 }' \
    results/arena-summary.csv | tee -a results/run1.log
printf 'csv=results/arena-rounds.csv summary=results/arena-summary.csv\n'
