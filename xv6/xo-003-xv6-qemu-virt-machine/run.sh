#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESULTS="$HERE/results"
IMAGE="${IMAGE:-geek-eda:xv6}"

command -v docker >/dev/null
command -v dtc >/dev/null || {
  echo "需要 device-tree-compiler（dtc）；macOS 可 brew install dtc，Debian/Ubuntu 可 apt install device-tree-compiler。" >&2
  exit 1
}
mkdir -p "$RESULTS"

docker run --rm \
  -v "$HERE:/work/xo003:ro" \
  -v "$RESULTS:/out" \
  -w /work \
  "$IMAGE" bash /work/xo003/experiment.sh

for mem in 64 128 256; do
  dtc -I dtb -O dts \
    -o "$RESULTS/virt-${mem}m.dts" \
    "$RESULTS/virt-${mem}m.dtb" \
    > "$RESULTS/dtc-${mem}m.log" 2>&1
done

python3 "$HERE/verify_map.py" \
  "$RESULTS/virt-128m.dts" \
  "$RESULTS/info-mtree.log" \
  "$RESULTS/kernel-symbols.txt" \
  | tee "$RESULTS/map-check.txt"
