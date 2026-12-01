#!/usr/bin/env bash
# Reproduce the four direct-mode decisions on checker.cpp with a fresh cache:
# cold miss, no-change direct hit, comment-only change (direct miss falling
# back to a preprocessed hit), real content change (true miss).
set -euo pipefail
cd "$(dirname "$0")/.."

export CCACHE_DIR="$PWD/.ccache-debug"
export CCACHE_DIRECT=true
unset CCACHE_NODIRECT
rm -rf "$CCACHE_DIR" debug
mkdir -p debug
bash tools/gen_header.sh base >/dev/null
make clean-obj >/dev/null

run_dbg() {
  local tag=$1
  rm -f build/checker.o
  rm -rf debug
  mkdir debug
  CCACHE_DEBUG=1 CCACHE_DEBUGDIR="$PWD/debug" make build/checker.o >/dev/null
  local log
  log=$(find debug -name '*.ccache-log' | head -1)
  echo "--- $tag ---"
  grep -E 'Trying direct|manifest|Result:|Executing /usr/bin/g\+\+' "$log" \
    | sed -E 's/^\[[^]]+\] //'
}

run_dbg "1 cold base build"
run_dbg "2 no-change rebuild"
bash tools/gen_header.sh comment >/dev/null
run_dbg "3 comment-only header change"
bash tools/gen_header.sh content >/dev/null
run_dbg "4 header content value change"
bash tools/gen_header.sh base >/dev/null
ccache -s
