#!/usr/bin/env bash
# 跨模式等价性、种子敏感性、确定性与非法种子阴性对照；每条命令先回显再执行。
set -euo pipefail
cd "$(dirname "$0")"
SIM1=./obj/seed-1/seed_demo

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
echo '== build two binaries with macro seeds 1 and 7 =='
run make build SEED=1
run make build SEED=7

echo
echo '== cross-mode equivalence: plusarg seed vs baked macro seed, TXNS=100003 =='
run "$SIM1" +SEED=1 +TXNS=100003
run ./obj/seed-1/seed_demo +TXNS=100003
run "$SIM1" +SEED=7 +TXNS=100003
run ./obj/seed-7/seed_demo +TXNS=100003

echo
echo '== seed sensitivity: different seeds must fold different checksums =='
run "$SIM1" +SEED=2 +TXNS=100003
run "$SIM1" +SEED=3 +TXNS=100003
run "$SIM1" +SEED=34 +TXNS=100003

echo
echo '== determinism: same plusarg seed repeated must be identical =='
run "$SIM1" +SEED=13 +TXNS=100003
run "$SIM1" +SEED=13 +TXNS=100003

echo
echo '== negative control: zero seed must be rejected =='
run "$SIM1" +SEED=0 +TXNS=1000 || echo "zero seed rejected as expected (exit $?)"
