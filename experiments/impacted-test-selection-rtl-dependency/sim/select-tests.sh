#!/usr/bin/env bash
# 用法: select-tests.sh <manifest> [--no-audit] -- <changed-path>...
# 输出选中的 testbench（每行一个），并在 stderr 打印决策原因。
# 触发全量回退的三种情况：
#   1. 清单审计不过（真实依赖与清单不一致，如漏边）
#   2. 改动命中构建脚本/编译选项（所有 testbench 共享）
#   3. 改动文件不在清单覆盖范围内（未知依赖边）
set -euo pipefail
cd "$(dirname "$0")/.."

manifest=$1; shift
do_audit=1
if [ "${1:-}" = "--no-audit" ]; then do_audit=0; shift; fi
[ "${1:-}" = "--" ] && shift
if [ $# -eq 0 ]; then echo "缺少 changed-path" >&2; exit 2; fi

all_tests=$(cut -f1 "$manifest" | sort -u)

build_files_re='^(Makefile|sim/.*|run\.sh|verify\.sh|run-in-docker\.sh)$'

if [ "$do_audit" -eq 1 ]; then
  if ! sim/audit-manifest.sh "$manifest" > build/audit.log 2>&1; then
    cat build/audit.log >&2
    echo "SELECT: FALLBACK-FULL reason=audit-failed" >&2
    echo "$all_tests"
    exit 0
  fi
  echo "SELECT: audit passed" >&2
fi

for f in "$@"; do
  if [[ "$f" =~ $build_files_re ]]; then
    echo "SELECT: FALLBACK-FULL reason=build-script-changed file=$f" >&2
    echo "$all_tests"
    exit 0
  fi
  if ! awk -F'\t' -v p="$f" '$2==p{found=1} END{exit !found}' "$manifest"; then
    echo "SELECT: FALLBACK-FULL reason=uncovered-path file=$f" >&2
    echo "$all_tests"
    exit 0
  fi
done

selected=$(awk -F'\t' -v files=" $* " '
  BEGIN { n = split(files, tmp, " "); for (i=1;i<=n;i++) if (tmp[i]!="") chg[tmp[i]]=1 }
  chg[$2] { print $1 }
' "$manifest" | sort -u)

echo "SELECT: IMPACTED-ONLY reason=manifest-lookup changed=[$*]" >&2
echo "$selected"
