#!/usr/bin/env bash
# 机械核验矩阵结果与最终进程表，规则任何一条不满足即非零退出。
set -u
dir="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
source "${dir}/lib.sh"
matrix="${1:?usage: verify.sh <matrix.tsv>}"

fail=0
check() {
  local desc="$1" cond="$2"
  if eval "${cond}"; then
    echo "PASS ${desc}"
  else
    echo "FAIL ${desc}"
    fail=1
  fi
}

row() { awk -F '\t' -v v="$1" -v m="$2" '$1==v && $2==m {print $3, $4, $5; exit}' "${matrix}"; }

read -r rc wall left < <(row bare_timeout hang)
check "A/hang 裸 timeout 残留 1 个 setsid 逃逸 helper" "[[ ${left} -eq 1 ]]"
check "A/hang timeout 退出码为 124" "[[ ${rc} -eq 124 ]]"

read -r rc wall left < <(row bare_timeout fast)
check "A/fast 正常作业零残留" "[[ ${left} -eq 0 ]]"
check "A/fast 退出码为 0" "[[ ${rc} -eq 0 ]]"

read -r rc wall left < <(row pgroup hang)
check "B/hang 组内 worker 被回收、setsid 逃逸 helper 仍残留 1 个" "[[ ${left} -eq 1 ]]"
check "B/hang 退出码为信号类 143/137" "[[ ${rc} -eq 143 || ${rc} -eq 137 ]]"
check "B/hang 约 2 秒返回而非等满 30 秒" "[[ ${wall} -le 4 ]]"

read -r rc wall left < <(row pgroup fast)
check "B/fast 正常作业零残留" "[[ ${left} -eq 0 ]]"
check "B/fast 退出码为 0" "[[ ${rc} -eq 0 ]]"

read -r rc wall left < <(row trap hang)
check "C/hang 进程树递归清理零残留（含逃逸 helper）" "[[ ${left} -eq 0 ]]"
check "C/hang timeout 语义退出码为 124" "[[ ${rc} -eq 124 ]]"

read -r rc wall left < <(row trap fast)
check "C/fast 正常作业零残留" "[[ ${left} -eq 0 ]]"
check "C/fast 退出码为 0" "[[ ${rc} -eq 0 ]]"

check "终态进程表无 lc033 marker 进程残留" "[[ $(marker_count) -eq 0 ]]"

if [[ ${fail} -eq 0 ]]; then
  echo "VERIFY ALL-OK"
  exit 0
fi
echo "VERIFY FAILED"
exit 1
