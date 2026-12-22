#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p results
: > results/run1.log

BIN="tcache_probe"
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
    printf 'SOURCE path=malloc/malloc.c sha256=%s\n' "$(sha256sum "$SRC" | awk '{print $1}')"
    printf 'SOURCE pkg=%s\n' "${GLIBC_SOURCE_PKG:-unspecified}"
    grep -nE '^# define TCACHE_MAX_BINS|^# define TCACHE_FILL_COUNT|^#define PROTECT_PTR|^typedef struct tcache_entry|^typedef struct tcache_perthread_struct|^static __thread tcache_perthread_struct|^tcache_key_initialize|^tcache_put \(mchunkptr|^tcache_get_n \(size_t|^tcache_init\(void\)|^__libc_malloc \(size_t|^__libc_free \(void|^_int_free \(mstate|e->key = tcache_key|e->next = PROTECT_PTR|e->key = 0;|counts\[tc_idx\] > 0|counts\[tc_idx\] < mp_.tcache_count|double free detected in tcache 2|double free or corruption \(fasttop\)|^int_mallinfo \(mstate' "$SRC" | sed 's/^/SOURCE_LINE /'
  else
    printf 'SOURCE unavailable=1 (set GLIBC_SRC to a glibc 2.39 tree to verify source lines)\n'
  fi

  rm -f "$BIN"
  make
  test -x ./"$BIN"
} 2>&1 | tee -a results/run1.log

for c in lifo fastbin unsorted key; do
  ./"$BIN" "$c" 2>&1 | tee -a results/run1.log
done

for c in df_tcache df_fastbin; do
  printf 'CASE %s\n' "$c" | tee -a results/run1.log
  set +e
  ( exec 2>/dev/null; bash -c "./$BIN $c" >> results/run1.log 2>&1 )
  rc=$?
  set -e
  printf 'DF %s rc=%d\n' "$c" "$rc" | tee -a results/run1.log
done

printf 'DONE lines=%s\n' "$(wc -l < results/run1.log)" | tee -a results/run1.log
