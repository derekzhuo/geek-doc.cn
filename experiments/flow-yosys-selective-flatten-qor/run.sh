#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p results logs
: > results/run1.log
exec > >(tee -a results/run1.log) 2>&1

echo '$ bash run.sh'
echo "date_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "platform=$(uname -s)/$(uname -m)"
YOSYS_BIN="${YOSYS:-yosys}"
"$YOSYS_BIN" -V
python3 --version

run_mode() {
    local mode="$1"
    echo
    echo "================ MODE ${mode} ================"
    "$YOSYS_BIN" -s "scripts/${mode}.ys" 2>&1 | tee "logs/${mode}.log"
}

"$YOSYS_BIN" -s scripts/preflight.ys 2>&1 | tee logs/preflight.log
for mode in hier partial full; do
    run_mode "$mode"
done

python3 scripts/analyze.py
echo
echo 'Analysis complete: results/summary.csv results/modules.csv results/visibility.csv results/cell_types.csv'
