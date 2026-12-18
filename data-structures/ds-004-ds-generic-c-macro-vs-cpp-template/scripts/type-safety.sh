#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

CC="${CC:-gcc}"
CXX="${CXX:-g++}"
CFLAGS="${CFLAGS:--O2 -std=c17 -Wall -Wextra -Werror -Wpedantic}"
CXXFLAGS="${CXXFLAGS:--O2 -std=c++17 -Wall -Wextra -Werror -Wpedantic}"
mkdir -p build/type-safety results

if $CC $CFLAGS -Isrc -c src/type_safety_macro.c \
    -o build/type-safety/macro.o > results/type-safety-macro.log 2>&1; then
  echo "TYPE_SAFETY impl=macro expected=rejected actual=accepted"
  exit 1
else
  echo "TYPE_SAFETY impl=macro expected=rejected actual=rejected"
fi

if $CXX $CXXFLAGS -Isrc -c src/type_safety_template.cpp \
    -o build/type-safety/template.o > results/type-safety-template.log 2>&1; then
  echo "TYPE_SAFETY impl=template expected=rejected actual=accepted"
  exit 1
else
  echo "TYPE_SAFETY impl=template expected=rejected actual=rejected"
fi

if $CC $CFLAGS -Isrc -c src/type_safety_void.c \
    -o build/type-safety/void.o > results/type-safety-void.log 2>&1; then
  echo "TYPE_SAFETY impl=void expected=accepted actual=accepted"
else
  echo "TYPE_SAFETY impl=void expected=accepted actual=rejected"
  cat results/type-safety-void.log
  exit 1
fi
