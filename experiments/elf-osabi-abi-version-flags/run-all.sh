#!/usr/bin/env bash
set -euo pipefail

EXP_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

docker run --rm -v "$EXP_DIR":/exp:ro -w /exp geek-eda:ccache bash run-x86.sh
docker run --rm -v "$EXP_DIR":/exp:ro -w /exp geek-eda:xv6 bash run-riscv.sh
