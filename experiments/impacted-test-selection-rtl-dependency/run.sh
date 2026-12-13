#!/usr/bin/env bash
# 本机直跑入口（需 iverilog 12+）
set -euo pipefail
cd "$(dirname "$0")"
bash sim/matrix.sh
