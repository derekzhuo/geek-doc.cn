#!/usr/bin/env bash
# 用法: run-test.sh <manifest> <tb_name>
# 按依赖清单取该 testbench 的源文件列表，编译并仿真，结果落 results/<tb>.log
set -euo pipefail
cd "$(dirname "$0")/.."

manifest=$1
tb=$2
mkdir -p build results

# iverilog 按命令行顺序编译，package 必须排在 import 它的模块前面
mapfile -t listed < <(awk -F'\t' -v t="$tb" '$1==t{print $2}' "$manifest")
pkgs=(); others=()
for f in "${listed[@]}"; do
  if grep -q '^package ' "$f"; then pkgs+=("$f"); else others+=("$f"); fi
done
mapfile -t srcs < <(printf '%s\n' "${pkgs[@]}" "${others[@]}" | awk '!seen[$0]++')
if [ ${#srcs[@]} -eq 0 ]; then
  echo "manifest 中找不到 $tb" >&2
  exit 2
fi

flags=()
while IFS= read -r line; do [ -n "$line" ] && flags+=("$line"); done < sim/iverilog-flags.cfg

vvp=build/${tb}.vvp
{
  echo "### iverilog ${flags[*]} ${srcs[*]} tb/${tb}.sv"
  iverilog "${flags[@]}" -o "$vvp" "${srcs[@]}" "tb/${tb}.sv"
  vvp "$vvp"
} 2>&1 | tee results/${tb}.log

grep -q "TB RESULT: ${tb} PASS" results/${tb}.log
