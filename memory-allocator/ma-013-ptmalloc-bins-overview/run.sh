#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p results

BIN="bins_probe"
trap 'rm -f "$BIN"' EXIT

make clean >/dev/null 2>&1 || true
make >/dev/null

{
  printf 'RUN utc=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf 'ENV os="%s" arch=%s kernel=%s page=%s\n' \
    "$(. /etc/os-release && printf '%s' "$PRETTY_NAME")" \
    "$(uname -m)" "$(uname -r)" "$(getconf PAGESIZE)"
  printf 'ENV gcc=%s glibc_ldd=%s libc6_pkg=%s\n' \
    "$(gcc -dumpfullversion)" \
    "$(ldd --version | head -n 1)" \
    "$(dpkg-query -W -f='${Package} ${Version} ${Architecture}\n' libc6 2>/dev/null || true)"
  printf 'BUILD cc=gcc flags="-O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE"\n'

  SRC=""
  if [[ -n "${GLIBC_SRC:-}" && -f "$GLIBC_SRC/malloc/malloc.c" ]]; then
    SRC="$GLIBC_SRC/malloc/malloc.c"
  fi
  if [[ -z "$SRC" ]]; then
    for cand in /usr/src/glibc*/malloc/malloc.c; do
      if [[ -f "$cand" ]]; then SRC="$cand"; break; fi
    done
  fi
  if [[ -n "$SRC" ]]; then
    printf 'SOURCE path=malloc/malloc.c sha256=%s\n' "$(sha256sum "$SRC" | awk '{print $1}')"
    printf 'SOURCE pkg=%s\n' "${GLIBC_SOURCE_PKG:-unspecified}"
    grep -nE '^# define TCACHE_MAX_BINS|^# define TCACHE_FILL_COUNT|^# define tidx2usize|^#define NBINS|^#define NSMALLBINS|^#define MIN_LARGE_SIZE|^#define smallbin_index|^#define unsorted_chunks|^#define BINMAPSIZE|^#define fastbin_index|^#define MAX_FAST_SIZE|^#define NFASTBINS|^__libc_malloc|^__libc_free|^_int_malloc|^_int_free|^_int_free_merge_chunk|^int_mallinfo|^__libc_mallinfo2|^__malloc_stats' "$SRC" | sed 's|^|SOURCE_LINE |'
  else
    printf 'SOURCE unavailable=1 (set GLIBC_SRC to a glibc 2.39 tree to verify source lines)\n'
  fi
} | tee results/run1.log

set -o pipefail
./"$BIN" 2>&1 | tee -a results/run1.log
