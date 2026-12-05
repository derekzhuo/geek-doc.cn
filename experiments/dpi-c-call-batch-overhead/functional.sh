#!/usr/bin/env bash
# 功能等价、尾包/越界边界与注错阴性对照；每条命令先回显再执行。
set -euo pipefail
cd "$(dirname "$0")"
SIM=./obj/sim/dpi_batch

run() {
  echo "$*"
  "$@"
}

echo '== environment =='
date -u '+%Y-%m-%d %H:%M:%S +0000'
verilator --version
g++ --version | head -1
uname -a

echo
echo '== functional equivalence, TXNS=100003 =='
run "$SIM" +MODE=PER +TXNS=100003
run "$SIM" +MODE=BATCH +BLOCK=256 +TXNS=100003
run "$SIM" +MODE=BATCH +BLOCK=7 +TXNS=100003

echo
echo '== boundary: block larger than txns =='
run "$SIM" +MODE=BATCH +BLOCK=4096 +TXNS=100

echo
echo '== boundary: block=1 equals per-call count =='
run "$SIM" +MODE=BATCH +BLOCK=1 +TXNS=1000

echo
echo '== boundary: max block 65536 with tail packet =='
run "$SIM" +MODE=BATCH +BLOCK=65536 +TXNS=2000003

echo
echo '== negative control: injected bit flip at item 12345 =='
run "$SIM" +MODE=PER +TXNS=100003 +INJECT=12345
run "$SIM" +MODE=BATCH +BLOCK=256 +TXNS=100003 +INJECT=12345
run "$SIM" +MODE=BATCH +BLOCK=7 +TXNS=100003 +INJECT=12345
