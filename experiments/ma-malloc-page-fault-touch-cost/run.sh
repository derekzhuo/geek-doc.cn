#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

REPS="${REPS:-9}"
MODES="${*:-default nohuge}"
CFLAGS="${CFLAGS:--O2 -std=c11 -Wall -Wextra -Wpedantic}"
export CFLAGS
mkdir -p results
make all >/dev/null

printf 'CMD bash run.sh %s\n' "$*"
printf 'ENV date=%s\n' "$(date -u +%F)"
# /etc/os-release is read only for the distribution name and version.
. /etc/os-release
printf 'ENV os=%s-%s\n' "${ID:-unknown}" "${VERSION_ID:-unknown}"
printf 'ENV arch=%s\n' "$(uname -m)"
printf 'ENV kernel=%s\n' "$(uname -r)"
printf 'ENV gcc=%s\n' "$(gcc -dumpfullversion)"
printf 'ENV glibc=%s\n' "$(ldd --version | awk 'NR == 1 { print $NF }')"
printf 'ENV page_bytes=%s\n' "$(getconf PAGE_SIZE)"
printf 'ENV thp_enabled=%s\n' "$(cat /sys/kernel/mm/transparent_hugepage/enabled 2>/dev/null || printf unavailable)"
printf 'ENV buffer_mib=64 reps_per_group=%s compile_cflags="%s"\n' "$REPS" "$CFLAGS"

for thp in $MODES; do
    if [[ "$thp" != "default" && "$thp" != "nohuge" ]]; then
        printf 'invalid THP mode: %s (expected default or nohuge)\n' "$thp" >&2
        exit 2
    fi
    for scenario in malloc memset page; do
        raw="results/${thp}-${scenario}.log"
        : >"$raw"
        for ((rep = 1; rep <= REPS; ++rep)); do
            # Each invocation is a fresh process and a fresh 64 MiB mapping.
            ./bin/malloc_touch "$scenario" "$thp" >>"$raw"
        done
        cat "$raw"
        grep '^RESULT' "$raw" | awk -v scenario="$scenario" -v thp="$thp" \
            -v reps="$REPS" -f summarize.awk
        printf 'SUMMARY scenario=%s thp=%s pass=%s fail=%s\n' \
            "$scenario" "$thp" \
            "$(grep -c 'result=PASS' "$raw")" \
            "$(grep -c 'result=FAIL' "$raw")"
    done
done
