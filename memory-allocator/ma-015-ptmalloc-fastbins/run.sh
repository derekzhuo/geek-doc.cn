#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p results
: > results/run1.log

BIN="fastbin_probe"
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
    grep -nE '^#define PROTECT_PTR|^#define DEFAULT_MXFAST|^#define SMALLBIN_CORRECTION|^#define MIN_LARGE_SIZE|^#define in_smallbin_range|^#define fastbin_index|^#define MAX_FAST_SIZE|^#define NFASTBINS|^#define FASTBIN_CONSOLIDATION_THRESHOLD|^_int_malloc \(mstate|^_int_free \(mstate|^static void malloc_consolidate|^mtrim \(mstate|^int_mallinfo|^weak_alias \(__malloc_trim|if \(\(unsigned long\) \(nb\) <= \(unsigned long\) \(get_max_fast|if \(\(unsigned long\)\(size\) <= \(unsigned long\)\(get_max_fast|double free or corruption \(fasttop\)|invalid fastbin entry \(free\)|malloc_consolidate \(av\);|have_fastchunks|tc_victim = \*fb|malloc\(\): memory corruption \(fast\)|free\(\): invalid next size \(fast\)' "$SRC" | sed 's/^/SOURCE_LINE /'
  else
    printf 'SOURCE unavailable=1 (set GLIBC_SRC to a glibc 2.39 tree to verify source lines)\n'
  fi

  rm -f "$BIN"
  make
  test -x ./"$BIN"
} 2>&1 | tee -a results/run1.log

for c in spill lifo consolidate_large trim; do
  ./"$BIN" "$c" 2>&1 | tee -a results/run1.log
done

printf 'CASE lifo_pure (GLIBC_TUNABLES=glibc.malloc.tcache_count=0)\n' | tee -a results/run1.log
env GLIBC_TUNABLES=glibc.malloc.tcache_count=0 ./"$BIN" lifo_pure 2>&1 | tee -a results/run1.log

for c in df_fastbin df_nonhead; do
  printf 'CASE %s\n' "$c" | tee -a results/run1.log
  set +e
  ( exec 2>/dev/null; bash -c "./$BIN $c" >> results/run1.log 2>&1 )
  rc=$?
  set -e
  printf 'DF %s rc=%d\n' "$c" "$rc" | tee -a results/run1.log
done

printf 'DONE lines=%s\n' "$(wc -l < results/run1.log | tr -d ' ')" | tee -a results/run1.log
