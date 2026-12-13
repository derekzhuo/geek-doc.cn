#!/usr/bin/env bash
# 容器内全流程：构建 → 自由调度 → 独立绑核 → 2:1 超售 → 4:1 极端超售。
# 每个日志首行回显对应命令，与文档终端卡片的 cmd 字段逐字一致。
set -euo pipefail
cd "$(dirname "$0")"

echo "== [1/5] build (g++ $(g++ --version | awk 'NR==1 {print $NF}')) =="
make all

echo "== [2/5] group A: free scheduling =="
{ printf 'bash tools/free.sh\n'; bash tools/free.sh; } 2>&1 | tee results/free.log

echo "== [3/5] group B: per-worker pinned CPUs =="
{ printf 'bash tools/pinned.sh\n'; bash tools/pinned.sh; } 2>&1 | tee results/pinned.log

echo "== [4/5] group C: 8 workers overlapping on 4 CPUs =="
{ printf 'bash tools/overlap.sh\n'; bash tools/overlap.sh; } 2>&1 | tee results/overlap.log

echo "== [5/5] group D: 8 workers squeezed on 2 CPUs =="
{ printf 'bash tools/extreme.sh\n'; bash tools/extreme.sh; } 2>&1 | tee results/extreme.log

echo "ALL DONE"
