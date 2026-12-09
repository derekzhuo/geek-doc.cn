#!/usr/bin/env bash
# 隔离副本重跑 run.sh，再对 results/ 做确定性断言。
# 不测量任何耗时；所有断言针对退出码、符号名与输出内容。
set -u

SRC="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp -R "$SRC/." "$WORK/"
cd "$WORK"
chmod +x run.sh preflight.sh
bash run.sh >/tmp/dpi_abi_verify_run.log 2>&1
RUN_RC=$?
if [ "$RUN_RC" -ne 0 ]; then
  echo "run.sh failed rc=$RUN_RC, see /tmp/dpi_abi_verify_run.log"
  exit 1
fi

RES=results
pass=0; fail=0
check() {
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then
    printf 'PASS %s\n' "$name"; pass=$((pass + 1))
  else
    printf 'FAIL %s\n' "$name"; fail=$((fail + 1))
  fi
}
grepq() { grep -Fq "$1" "$2"; }
section() { sed -n "/--- $1 run ---/,/exit=/p" "$2"; }

b0="$(section B0 "$RES/bad_runs.log")"; export b0
b1="$(section B1 "$RES/bad_runs.log")"; export b1
b2="$(section B2 "$RES/bad_runs.log")"; export b2
clean_v1="$(sed -n '/--- clean v1 run ---/,/exit=/p' "$RES/layout_drift.log")"; export clean_v1
drift="$(sed -n '/--- drift run/,/exit=/p' "$RES/layout_drift.log")"; export drift
clean_v2="$(sed -n '/--- clean v2 run ---/,/exit=/p' "$RES/layout_drift.log")"; export clean_v2

# ---- 环境与探针 ----
check "env logs g++ 13.3.0" grepq "g++ (Ubuntu 13.3.0" "$RES/env.log"
check "abi probe default = 1" grepq "CXX11_ABI=1" "$RES/abi_probe.log"
check "abi probe override = 0" grepq "CXX11_ABI=0" "$RES/abi_probe.log"

# ---- 坏例运行症状 ----
check "B0 same-ABI baseline exits 0" bash -c 'grep -q "exit=0" <<<"$b0"'
check "B0 reports same length as input" bash -c '
  in_sz=$(sed -n "s/.*input size=\([0-9]*\).*/\1/p" <<<"$b0")
  lib_len=$(sed -n "s/.*lib reports len=\([0-9]*\).*/\1/p" <<<"$b0")
  [ -n "$in_sz" ] && [ "$in_sz" = "$lib_len" ]'
check "B1 exits clean but silently corrupts length (lib len 0 vs input 31)" bash -c '
  grep -q "exit=0" <<<"$b1" && \
  grep -q "input size=31" <<<"$b1" && \
  grep -q "lib reports len=0 " <<<"$b1"'
check "B2 both old ABI exits 0" bash -c 'grep -q "exit=0" <<<"$b2"'
check "B1 binary exists proving linker accepted extern C mismatch" test -x build/bad_b1

# ---- C++ 链接名对照 ----
check "named C++ linkage blocked at link with undefined reference" \
  grepq "undefined reference" "$RES/named_link.log"
check "named binary not produced" bash -c "test ! -e build/named_b3"

# ---- nm -C 符号证据 ----
check "a1 lib demangles std::__cxx11::basic_string" \
  grepq "std::__cxx11::basic_string" "$RES/nm_evidence.log"
check "a0 lib demangles plain std::string without __cxx11" \
  grepq "dpi_named_set_label(void*, std::string const&)" "$RES/nm_evidence.log"
check "a0 raw mangled symbol contains old-string RKSs tag" \
  grepq "RKSs" "$RES/nm_evidence.log"
check "extern C dpi_bad_set_label exported unmangled in both libs" \
  bash -c "[ \$(grep -c ' T dpi_bad_set_label' "$RES/nm_evidence.log") -eq 2 ]"
check "ldd records libstdc++.so.6 dependency" \
  grepq "libstdc++.so.6" "$RES/nm_evidence.log"

# ---- 好例四组合 ----
check "good matrix has 4 combos" bash -c "[ \$(grep -c 'link=ok' "$RES/good_matrix.log") -eq 4 ]"
check "good combos all exit 0" bash -c "[ \$(grep -c 'exit=0' "$RES/good_matrix.log") -eq 4 ]"
check "good business output identical across combos" \
  grepq "distinct business outputs across 4 combos: 1" "$RES/good_matrix.log"
check "good output carries 64-bit token and name" \
  grepq "MAGIC=0xdeadbeefcafe LEN=22 NAME=pod-handle-boundary-ok" "$RES/good_matrix.log"
check "good lib exports zero STL symbols" \
  grepq "STL symbols exported by libgood_a0.so: 0" "$RES/good_matrix.log"

# ---- 布局漂移 ----
check "clean v1 reads len=4096" bash -c 'grep -q "P0.*len=4096" <<<"$clean_v1"'
check "drift run disagrees with producer (P0 len not 4096)" \
  bash -c '! grep -q "P0.*len=4096" <<<"$drift"'
check "clean v2 reads len=4096" bash -c 'grep -q "P0.*len=4096" <<<"$clean_v2"'
check "sizeof v1 = 8" grepq "SIZEOF=8" "$RES/layout_drift.log"
check "sizeof v2 = 12" grepq "SIZEOF=12" "$RES/layout_drift.log"
check "manifest records both layout versions" \
  bash -c "awk -F'\t' 'NR>1{print \$3}' build/manifest.tsv | sort -u | grep -qx 1 && \
           awk -F'\t' 'NR>1{print \$3}' build/manifest.tsv | sort -u | grep -qx 2"

# ---- 预检清单 ----
check "preflight blocks bad boundary" grepq "PREFLIGHT RESULT=BLOCK" "$RES/preflight_bad.log"
check "preflight bad exit recorded 3" grepq "exit=3" "$RES/preflight_bad.log"
check "preflight passes good boundary" grepq "PREFLIGHT RESULT=PASS" "$RES/preflight_good.log"
check "preflight good exit recorded 0" grepq "exit=0" "$RES/preflight_good.log"
check "preflight blocks layout drift" grepq "PREFLIGHT RESULT=BLOCK" "$RES/preflight_layout.log"
check "preflight layout drift exit recorded 3" grepq "exit=3" "$RES/preflight_layout.log"
check "preflight passes clean v2 manifest" grepq "PREFLIGHT RESULT=PASS" "$RES/preflight_layout_clean.log"
check "preflight clean v2 exit recorded 0" grepq "exit=0" "$RES/preflight_layout_clean.log"

echo "----------------------------------------"
echo "checks pass=$pass fail=$fail"
if [ "$fail" -ne 0 ]; then
  echo "VERIFY FAILED"
  exit 1
fi
echo "VERIFY ALL-OK"
