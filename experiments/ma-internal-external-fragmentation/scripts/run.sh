#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

printf '$ bash scripts/run.sh\n'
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
printf 'glibc_version='
ldd --version | sed -n '1p'
printf 'page_size_bytes='
getconf PAGESIZE

make CC="${CC:-gcc}"

mkdir -p results
csv=results/metrics.csv
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

csv_header='CSV,scenario,phase,live_small_blocks,requested_small_bytes,usable_small_bytes,big_request_bytes,big_usable_bytes,arena_bytes,uordblks_bytes,fordblks_bytes,hole_bytes,top_free_bytes,ordblks,smblks,fsmblks,hblks,hblkhd,rss_kb,vmsize_kb'
printf '%s\n' "${csv_header#CSV,}" > "$csv"

run_case() {
  local label="$1"
  shift
  echo
  echo "== ${label} =="
  ./fragmentation_probe "$@" > "$tmp_dir/case.out"
  grep -v '^CSV,' "$tmp_dir/case.out" || true
  grep '^CSV,' "$tmp_dir/case.out" | sed 's/^CSV,//' >> "$csv"
}

run_case '1: internal size-class tail, 20000 x 41 B' internal
run_case '2: external holes, alternating free' interleaved
run_case '3: external holes, contiguous free' grouped

echo
echo '== 4: malloc_info free-chunk sizes immediately after release =='
hole_csv=results/free-chunks.csv
printf 'scenario,free_hole_bytes,largest_free_chunk_bytes,free_chunk_count,fragmentation_index_pct\n' > "$hole_csv"
for pattern in interleaved grouped; do
  xml="results/malloc_info-${pattern}.xml"
  ./fragmentation_probe "xml-${pattern}" > "$xml"
  echo "-- ${pattern}"
  grep -E '<(size|unsorted|small|large) ' "$xml" || true

  total=0
  largest=0
  count=0
  while IFS= read -r line; do
    from_raw="$(printf '%s\n' "$line" | sed -n -E 's/.* from="([0-9]+)".*/\1/p')"
    chunks="$(printf '%s\n' "$line" | sed -n -E 's/.* count="([0-9]+)".*/\1/p')"
    [[ -n "$from_raw" && -n "$chunks" ]] || continue
    # malloc_info 的尺寸低位带有 PREV_INUSE 标志，计算实际 chunk 大小时去掉。
    chunk_bytes=$((from_raw & ~1))
    total=$((total + chunk_bytes * chunks))
    count=$((count + chunks))
    if (( chunk_bytes > largest )); then
      largest=$chunk_bytes
    fi
  done < <(grep -E '<(size|unsorted|small|large) ' "$xml" || true)

  index="0.0000"
  if (( total > 0 )); then
    index="$(awk -v total="$total" -v largest="$largest" 'BEGIN { printf "%.4f", 100 * (1 - largest / total) }')"
  fi
  echo "free_hole_bytes=${total} largest_free_chunk_bytes=${largest} free_chunk_count=${count} fragmentation_index_pct=${index}"
  printf '%s,%s,%s,%s,%s\n' "$pattern" "$total" "$largest" "$count" "$index" >> "$hole_csv"
done

echo
echo "metrics_csv=${csv}"
echo "free_chunks_csv=${hole_csv}"
echo 'ALL_FRAGMENTATION_RUNS_PASSED'
