#!/bin/bash
set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT" || exit 1
export PATH="$ROOT/.venv/bin:/usr/local/bin:/usr/bin:/bin"
mkdir -p results build
: > results/raw-exits.log

variants=(full partial_good keep_valid stale_requeue)
for variant in "${variants[@]}"; do
    case "$variant" in
        full) define=VARIANT_FULL ;;
        partial_good) define=PARTIAL_GOOD ;;
        keep_valid) define=MUTATE_KEEP_VALID ;;
        stale_requeue) define=MUTATE_STALE_REQUEUE ;;
    esac
    echo "RUN_BEGIN variant=$variant define=$define"
    make sim VARIANT="$variant" SIM_BUILD="build/$variant" \
        COCOTB_RESULTS_FILE="$ROOT/results/$variant.xml" \
        COMPILE_ARGS="-D$define" >"results/$variant.log" 2>&1
    rc=$?
    cat "results/$variant.log"
    echo "RAW_SIM_EXIT variant=$variant exit=$rc" | tee -a results/raw-exits.log
done

python3 audit_logs.py results
audit_rc=$?
echo "AUDIT_EXIT exit=$audit_rc"
if [ "$audit_rc" -ne 0 ]; then
    exit "$audit_rc"
fi

python3 audit_logs.py results --self-test
selftest_rc=$?
echo "NEGATIVE_AUDIT_EXIT exit=$selftest_rc"
exit "$selftest_rc"
