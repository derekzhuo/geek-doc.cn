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
printf 'glibc='
ldd --version | head -n 1
printf 'page_size='
getconf PAGESIZE

make CC="${CC:-gcc}"

total_checks=0
total_failures=0

run_case() {
  local output status=0 case_checks case_failures
  output=$("$@" 2>&1) || status=$?
  printf '%s\n' "$output"

  if [[ ! "$output" =~ CHECKS\ scenario=[^[:space:]]+\ total=([0-9]+)\ failed=([0-9]+) ]]; then
    printf 'missing CHECKS summary for %s\n' "$*" >&2
    return 1
  fi
  case_checks=${BASH_REMATCH[1]}
  case_failures=${BASH_REMATCH[2]}
  total_checks=$((total_checks + case_checks))
  total_failures=$((total_failures + case_failures))

  if ((status != 0)); then
    return "$status"
  fi
}

run_case ./ma_brk_probe direct
run_case ./ma_brk_probe small

for size in \
  122880 126976 128000 129024 130048 130560 131072 131584 132096 \
  132608 133120 133632 134144 134656 135168 \
  262144 1048576 8388608; do
  run_case ./ma_brk_probe probe "$size"
done

if ((total_failures != 0)); then
  printf 'ALL_MA003_CHECKS_FAILED failures=%d checks=%d\n' \
    "$total_failures" "$total_checks"
  exit 1
fi

printf 'ALL_MA003_SCENARIOS_PASSED checks=%d failures=0\n' "$total_checks"
