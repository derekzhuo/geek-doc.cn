#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

printf '$ bash run.sh\n'
printf 'date_utc='
date -u '+%Y-%m-%dT%H:%M:%SZ'
printf 'kernel='
uname -srmo
if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  source /etc/os-release
  printf 'os=%s\n' "${PRETTY_NAME:-unknown}"
fi
printf 'gcc_version='
gcc -dumpfullversion -dumpversion
ldd --version
make CC="${CC:-gcc}"
./ma_process_map
