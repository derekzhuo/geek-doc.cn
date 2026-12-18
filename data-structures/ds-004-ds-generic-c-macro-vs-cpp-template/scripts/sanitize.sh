#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

san_flags="-O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer -Wall -Wextra -Werror -Wpedantic"
mkdir -p build/sanitize

for impl in macro void template; do
  echo "SANITIZE_BUILD impl=$impl"
  make "build/sanitize/test-$impl" \
    STACK_TYPE_COUNT=3 \
    CFLAGS="-std=c17 $san_flags" \
    CXXFLAGS="-std=c++17 $san_flags"
  echo "SANITIZE_RUN impl=$impl"
  ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
  UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
    "./build/sanitize/test-$impl"
done

echo "SANITIZE_ALL_PASS impls=macro,void,template types=3"
