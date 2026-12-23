#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p results
: > results/run1.log

BIN="unsorted_probe"
trap 'rm -f "$BIN"' EXIT

{
  printf '$ bash run.sh\n'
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
  else
    for cand in /usr/src/glibc*/malloc/malloc.c; do
      if [[ -f "$cand" ]]; then SRC="$cand"; break; fi
    done
  fi
  if [[ -n "$SRC" ]]; then
    printf 'SOURCE path=malloc/malloc.c lines=%s sha256=%s\n' \
      "$(wc -l < "$SRC" | tr -d ' ')" "$(sha256sum "$SRC" | awk '{print $1}')"
    printf 'SOURCE pkg=%s\n' "${GLIBC_SOURCE_PKG:-unspecified}"
    grep -nE '^#define NBINS |^#define MIN_LARGE_SIZE |^#define in_smallbin_range|^#define smallbin_index|^#define largebin_index_64|^#define unsorted_chunks|^#define BINMAPSHIFT|^#define idx2block|^#define idx2bit|^#define mark_bin|^struct malloc_state|^  mchunkptr top;|^  mchunkptr last_remainder;|^  mchunkptr bins\[|^  unsigned int binmap\[|struct malloc_chunk\* fd;|struct malloc_chunk\* bk;|struct malloc_chunk\* fd_nextsize;|struct malloc_chunk\* bk_nextsize;|^#define bin_at|^#define first|^#define last|^unlink_chunk \(mstate|^_int_malloc \(mstate|^_int_free \(mstate|^_int_free_merge_chunk|^_int_free_create_chunk|^int_mallinfo|if \(\(victim = last \(bin\)\) != bin\)|stash them in the tcache|while \(\(victim = unsorted_chunks \(av\)->bk\) != unsorted_chunks \(av\)\)|victim == av->last_remainder &&|av->last_remainder = remainder;|if \(size == nb\)|Take now instead of binning if exact fit|unsorted_chunks \(av\)->bk = bck;|bck->fd = unsorted_chunks \(av\);|if \(in_smallbin_range \(size\)\)|victim_index = smallbin_index \(size\);|victim_index = largebin_index \(size\);|mark_bin \(av, victim_index\);|victim->bk = bck;|fwd->bk = victim;|bck->fd = victim;|victim = victim->bk_nextsize;|if \(victim != last \(bin\)|victim = victim->fd;|map = av->binmap\[block\];|while \(\(bit & map\) == 0\)|av->binmap\[block\] = map &= ~bit;|if \(tcache->counts\[tc_idx\] < mp_.tcache_count\)|Place the chunk in unsorted chunk list|p->fd = fwd;|p->bk = bck;|bck->fd = p;|fwd->bk = p;|p->fd_nextsize = NULL;|p->bk_nextsize = NULL;|set_foot\(p, size\);|av->system_mem - avail' "$SRC" | sed 's/^/SOURCE_LINE /'
  else
    printf 'SOURCE unavailable=1 (set GLIBC_SRC to a glibc 2.39 tree to verify source lines)\n'
  fi

  rm -f "$BIN"
  make
  test -x ./"$BIN"
} 2>&1 | tee -a results/run1.log

for c in unsorted_insert exact_hit archive_flow last_remainder; do
  printf 'CASE %s (GLIBC_TUNABLES=glibc.malloc.tcache_count=0)\n' "$c" | tee -a results/run1.log
  env GLIBC_TUNABLES=glibc.malloc.tcache_count=0 ./"$BIN" "$c" 2>&1 | tee -a results/run1.log
done

printf 'CASE tcache_gate (default tcache_count=7)\n' | tee -a results/run1.log
env -u GLIBC_TUNABLES ./"$BIN" tcache_gate 2>&1 | tee -a results/run1.log

printf 'DONE lines=%s\n' "$(wc -l < results/run1.log | tr -d ' ')" | tee -a results/run1.log
