#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"

echo "date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "system=$(uname -srm)"
if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    echo "os=${PRETTY_NAME:-unknown Linux}"
elif command -v sw_vers >/dev/null 2>&1; then
    echo "os=macOS $(sw_vers -productVersion)"
fi
echo "cc=$(${CC:-cc} --version | head -n 1)"
echo "cxx=$(${CXX:-c++} --version | head -n 1)"
echo "make=$(make --version | head -n 1)"

make run
