#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

printf 'DATE %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf 'SYSTEM '
uname -srm
printf 'CC '
"${CC:-cc}" --version | sed -n '1p'
printf 'CXX '
"${CXX:-c++}" --version | sed -n '1p'
printf 'BUILD_CC %s\n' "${CFLAGS:--O2 -g -Wall -Wextra -Werror -std=c11}"
printf 'BUILD_CXX %s\n' "${CXXFLAGS:--O2 -g -Wall -Wextra -Werror -std=c++17}"

make clean
make -j2
./build/malloc_free
./build/unique_ptr_ownership
./build/pmr_lifetime
