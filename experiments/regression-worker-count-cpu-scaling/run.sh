#!/usr/bin/env bash
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$ROOT"

WORKERS=${WORKERS:-"1 2 4 6 8 12 16 24"}
ROUNDS=${ROUNDS:-3}
TESTS=${TESTS:-48}
ITERS=${ITERS:-50000}
MEM_KIB=${MEM_KIB:-4096}
OUTDIR=${OUTDIR:-results}

if [[ -e "$OUTDIR/raw" ]]; then
    printf 'ERROR: %s/raw already exists; choose a fresh OUTDIR to avoid mixing runs.\n' "$OUTDIR" >&2
    exit 2
fi
if ! command -v python3 >/dev/null 2>&1; then
    printf 'ERROR: python3 is required for result aggregation.\n' >&2
    exit 2
fi

mkdir -p "$OUTDIR/raw" "$OUTDIR/negative"
make all

{
    printf 'date_utc=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    # shellcheck disable=SC1091
    . /etc/os-release
    printf 'os=%s\n' "$PRETTY_NAME"
    printf 'kernel=%s\n' "$(uname -r)"
    printf 'arch=%s\n' "$(uname -m)"
    printf 'cpu_online=%s\n' "$(nproc)"
    if [[ -r /sys/fs/cgroup/cpu.max ]]; then
        printf 'cgroup_cpu_max=%s\n' "$(cat /sys/fs/cgroup/cpu.max)"
    fi
    if [[ -r /sys/fs/cgroup/memory.max ]]; then
        printf 'cgroup_memory_max=%s\n' "$(cat /sys/fs/cgroup/memory.max)"
    fi
    printf 'compiler=%s\n' "$(g++ --version | head -n 1)"
    printf 'make=%s\n' "$(make --version | head -n 1)"
    printf 'tests=%s\n' "$TESTS"
    printf 'iterations_per_test=%s\n' "$ITERS"
    printf 'memory_kib_per_test=%s\n' "$MEM_KIB"
    printf 'rounds=%s\n' "$ROUNDS"
    printf 'worker_levels=%s\n' "$WORKERS"
} > "$OUTDIR/environment.txt"

MANIFEST="$OUTDIR/expected-signatures.tsv"
./build/regression_worker manifest \
    --tests "$TESTS" --iters "$ITERS" --memory-kib "$MEM_KIB" \
    --expected "$MANIFEST" | tee "$OUTDIR/manifest.log"

printf '== regression worker count scaling ==\n' | tee "$OUTDIR/matrix.log"
printf '$ bash run.sh\n' | tee -a "$OUTDIR/matrix.log"

read -r -a LEVELS <<< "$WORKERS"
for ((round = 1; round <= ROUNDS; ++round)); do
    if ((round % 2 == 1)); then
        ORDER=("${LEVELS[@]}")
    else
        ORDER=()
        for ((i = ${#LEVELS[@]} - 1; i >= 0; --i)); do
            ORDER+=("${LEVELS[$i]}")
        done
    fi
    for workers in "${ORDER[@]}"; do
        tag=$(printf 'w%02d-r%d' "$workers" "$round")
        printf 'RUN_MATRIX workers=%s round=%s\n' "$workers" "$round" \
            | tee -a "$OUTDIR/matrix.log"
        ./build/regression_worker run \
            --workers "$workers" --round "$round" --tests "$TESTS" \
            --iters "$ITERS" --memory-kib "$MEM_KIB" \
            --expected "$MANIFEST" --outdir "$OUTDIR/raw" --tag "$tag" \
            | tee -a "$OUTDIR/matrix.log"
    done
done

run_negative() {
    local name=$1
    shift
    set +e
    ./build/regression_worker run \
        --workers 2 --round 0 --tests 8 \
        --iters "$ITERS" --memory-kib "$MEM_KIB" \
        --expected "$MANIFEST" --outdir "$OUTDIR/negative" --tag "$name" \
        "$@" > "$OUTDIR/negative/$name.stdout.log" 2>&1
    local rc=$?
    set -e
    printf '%s\n' "$rc" > "$OUTDIR/negative/$name.rc"
    if [[ "$rc" -ne 1 ]]; then
        printf 'ERROR: negative control %s returned %s, expected runner rejection 1.\n' \
            "$name" "$rc" >&2
        exit 1
    fi
    cat "$OUTDIR/negative/$name.stdout.log" | tee -a "$OUTDIR/matrix.log"
}

run_negative neg-exit --fail-test 7
run_negative neg-signature --bad-signature-test 3

python3 tools/summarize.py "$OUTDIR" | tee "$OUTDIR/overview.txt"
python3 tools/verify.py "$OUTDIR" "$ROUNDS" | tee "$OUTDIR/verify.txt"
