#!/usr/bin/env bash
# 用法: audit-manifest.sh <manifest>
# Ground truth：静态引用分析——先建 module/package 符号索引，
# 再从每个 testbench 出发按符号引用做传递闭包，得到真实 rtl 依赖集合，
# 与清单逐 testbench 比对；漏边/多边均判失败，供选择器触发全量回退。
set -euo pipefail
cd "$(dirname "$0")/.."

manifest=$1
mkdir -p build
index=build/symbol-index.tsv
: > "$index"

# 符号 -> 定义文件（module / package）
for f in rtl/*.sv; do
  grep -oE '^(module|package)[[:space:]]+[A-Za-z_][A-Za-z0-9_]*' "$f" \
    | awk -v file="$f" '{print $2"\t"file}' >> "$index"
done

actual_deps() {
  local tb=$1
  local queue=("tb/${tb}.sv")
  local seen=""
  while [ ${#queue[@]} -gt 0 ]; do
    local cur=${queue[0]}
    queue=("${queue[@]:1}")
    case "$seen" in *"|$cur|"*) continue;; esac
    seen="$seen$cur|"
    while IFS=$'\t' read -r sym file; do
      if grep -Eq "(^|[^A-Za-z0-9_.])${sym}([^A-Za-z0-9_]|$)" "$cur" \
         && [[ "$file" == rtl/* ]] && [[ "$seen" != *"|$file|"* ]]; then
        queue+=("$file")
      fi
    done < "$index"
  done
  echo "$seen" | tr '|' '\n' | grep -E '^rtl/' | sort -u
}

rc=0
while IFS= read -r tb; do
  actual_deps "$tb" > build/${tb}.actual
  awk -F'\t' -v t="$tb" '$1==t{print $2}' "$manifest" | sort -u > build/${tb}.listed

  missing=$(comm -23 build/${tb}.actual build/${tb}.listed)
  extra=$(comm -13 build/${tb}.actual build/${tb}.listed)
  if [ -n "$missing" ] || [ -n "$extra" ]; then
    rc=1
    echo "AUDIT FAIL: $tb"
    [ -n "$missing" ] && echo "$missing" | sed 's/^/  漏边: /'
    [ -n "$extra" ]   && echo "$extra"   | sed 's/^/  多边: /'
  else
    echo "AUDIT OK: $tb ($(wc -l < build/${tb}.actual | tr -d ' ') 条依赖)"
  fi
done < <(cut -f1 "$manifest" | sort -u)

exit $rc
