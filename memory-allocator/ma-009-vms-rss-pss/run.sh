#!/usr/bin/env bash
set -euo pipefail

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
if [ -r /sys/kernel/mm/transparent_hugepage/enabled ]; then
    printf 'thp_enabled=%s\n' "$(tr '\n' ' ' < /sys/kernel/mm/transparent_hugepage/enabled)"
fi

make
./ma_vms_rss_pss
