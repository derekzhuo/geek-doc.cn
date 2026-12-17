#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
docker run --rm -v "$root:/work" -w /work geek-eda:ccache bash run.sh
