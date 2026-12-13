#!/usr/bin/env bash
# 真实不收敛证据：振荡环运行时撞到 100 趟上限，预期 SIGABRT / 134。
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p results
log=results/osc-runtime.log
set +e
obj_dir/osc/Vosc >"$log" 2>&1
code=$?
set -e
echo "osc exit=$code" | tee -a "$log"
if [ "$code" -ne 134 ]; then
  echo "expected 134 (SIGABRT), got $code" >&2
  exit 1
fi
grep -q 'did not converge' "$log"
echo "OSC_NONCONVERGE_PASS fatal message captured in $log"
echo
echo "== 振荡环运行实录（$log） =="
cat "$log"
echo
echo "== 生成代码中的 100 趟收敛守卫（0x64U = 100） =="
grep -rn -A2 '0x64U < __VicoIterCount' obj_dir/osc --include='*.cpp' | head -6
