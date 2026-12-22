#!/usr/bin/env bash
set -uo pipefail

IMAGE="${IMAGE:-geek-eda:xv6}"
PLATFORM="${PLATFORM:-linux/amd64}"
EXPECTED_IMAGE_ID="${EXPECTED_IMAGE_ID:-sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c}"
SOURCE_COMMIT="${SOURCE_COMMIT:-fa2ddcb7ca87a77af579380a6eafd5aff163b44f}"
TEST_TIMEOUT="${TEST_TIMEOUT:-1200}"
BOOT_TIMEOUT="${BOOT_TIMEOUT:-180}"
PHASES="${PHASES:-trace regression}"
HERE="$(cd "$(dirname "$0")" && pwd)"
RESULTS_DIR="${RESULTS_DIR:-$HERE/results/local-1}"
VOLUME="${VOLUME:-xo016-xv6-$$}"
CONTAINER_PREFIX="${CONTAINER_PREFIX:-xo016-xv6-$$}"
KEEP_VOLUME="${KEEP_VOLUME:-0}"
OVERWRITE="${OVERWRITE:-0}"
ORIGINAL_FILES="kernel/kalloc.c kernel/main.c kernel/defs.h"

mkdir -p "$RESULTS_DIR" || exit 2
RESULTS_DIR="$(cd "$RESULTS_DIR" && pwd)"

run_trace=0
run_regression=0
case " $PHASES " in
  *" trace "*) run_trace=1 ;;
esac
case " $PHASES " in
  *" regression "*) run_regression=1 ;;
esac
if [ "$run_trace" -eq 0 ] && [ "$run_regression" -eq 0 ]; then
  echo "PHASES must contain trace, regression, or both" >&2
  exit 2
fi

for phase in $PHASES; do
  case "$phase" in
    trace) target="$RESULTS_DIR/trace.log" ;;
    regression) target="$RESULTS_DIR/usertests-cpus1.log" ;;
    *) echo "unknown phase: $phase (expected trace or regression)" >&2; exit 2 ;;
  esac
  if [ "$OVERWRITE" != "1" ] && [ -e "$target" ]; then
    echo "[xo016] $target exists; choose a new RESULTS_DIR or set OVERWRITE=1" >&2
    exit 2
  fi
done

if [ "$OVERWRITE" = "1" ]; then
  existing="$(find "$RESULTS_DIR" -maxdepth 1 -type f -print -quit 2>/dev/null)"
  if [ -n "$existing" ]; then
    archive="$RESULTS_DIR/attempts/$(date -u +%Y%m%dT%H%M%SZ)-$$"
    mkdir -p "$archive" || exit 2
    find "$RESULTS_DIR" -maxdepth 1 -type f -exec cp -a {} "$archive"/ \;
    echo "[xo016] previous top-level results archived to $archive"
  fi
fi

cleanup() {
  docker rm -f "${CONTAINER_PREFIX}-trace" >/dev/null 2>&1 || true
  docker rm -f "${CONTAINER_PREFIX}-regression" >/dev/null 2>&1 || true
  if [ "$KEEP_VOLUME" != "1" ]; then
    docker volume rm "$VOLUME" >/dev/null 2>&1 || true
  else
    echo "[xo016] kept Docker volume: $VOLUME"
  fi
}
trap cleanup EXIT

actual_image_id="$(docker image inspect "$IMAGE" --format '{{.Id}}' 2>/dev/null || true)"
if [ -z "$actual_image_id" ]; then
  echo "[xo016] image not available: $IMAGE" >&2
  exit 2
fi
if [ -n "$EXPECTED_IMAGE_ID" ] && [ "$actual_image_id" != "$EXPECTED_IMAGE_ID" ]; then
  echo "[xo016] image ID $actual_image_id does not match $EXPECTED_IMAGE_ID" >&2
  echo "[xo016] review the toolchain change, then set EXPECTED_IMAGE_ID= explicitly" >&2
  exit 2
fi

if [ ! -s "$RESULTS_DIR/environment.log" ]; then
  {
    printf 'XO016_ENV_BEGIN\n'
    printf 'date_utc='; date -u '+%Y-%m-%dT%H:%M:%SZ'
    printf 'host_uname='; uname -srm
    printf 'docker='; docker version --format 'client={{.Client.Version}} server={{.Server.Version}}'
    printf 'image='; docker image inspect "$IMAGE" --format '{{.Id}} os={{.Os}} arch={{.Architecture}}'
    printf 'platform=%s\n' "$PLATFORM"
    printf 'source_commit_expected=%s\n' "$SOURCE_COMMIT"
    printf 'qemu_cpus=1 memory_mib=128\n'
    printf 'test_timeout_seconds=%s\n' "$TEST_TIMEOUT"
    printf 'boot_timeout_seconds=%s\n' "$BOOT_TIMEOUT"
    printf '\n$ cat /opt/eda-golden-xv6.lock\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" cat /opt/eda-golden-xv6.lock
    printf '\n$ qemu-system-riscv64 --version\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" qemu-system-riscv64 --version | head -n 1
    printf '\n$ riscv64-unknown-elf-gcc --version\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" riscv64-unknown-elf-gcc --version | head -n 1
    printf 'XO016_ENV_END\n'
  } 2>&1 | tee "$RESULTS_DIR/environment.log"
fi

docker volume create "$VOLUME" >/dev/null || exit 2

docker run --rm --platform "$PLATFORM" \
  -v "$VOLUME:/work" \
  -v "$RESULTS_DIR:/results" \
  "$IMAGE" bash -lc "
set -euo pipefail
if [ ! -d /work/xv6 ]; then
  cp -a /opt/xv6 /work/xv6
fi
cd /work/xv6
if [ -d /work/xo016-original ]; then
  for file in $ORIGINAL_FILES; do
    cp \"/work/xo016-original/\$file\" \"\$file\"
  done
fi
make clean >/dev/null
test \"\$(git rev-parse HEAD)\" = '$SOURCE_COMMIT'
git diff --quiet
git diff --cached --quiet
if [ ! -d /work/xo016-original ]; then
  for file in $ORIGINAL_FILES; do
    mkdir -p \"/work/xo016-original/\$(dirname \"\$file\")\"
    cp \"\$file\" \"/work/xo016-original/\$file\"
  done
fi
find kernel user mkfs -type f \\( -name '*.c' -o -name '*.h' -o -name '*.S' -o -name '*.ld' \\) -print0 |
  sort -z | xargs -0 sha256sum > /work/source-before.sha256
sha256sum Makefile >> /work/source-before.sha256
cp /work/source-before.sha256 /results/source-before.sha256
git rev-parse HEAD > /results/source-commit.txt
echo XO016_SOURCE_READY commit=\$(git rev-parse HEAD) files=\$(wc -l < /work/source-before.sha256)
" || exit 2

restore_originals() {
  docker run --rm --platform "$PLATFORM" \
    -v "$VOLUME:/work" \
    -v "$RESULTS_DIR:/results" \
    "$IMAGE" bash -lc "
set -euo pipefail
cd /work/xv6
for file in $ORIGINAL_FILES; do
  cp \"/work/xo016-original/\$file\" \"\$file\"
done
make clean >/dev/null
sha256sum -c /work/source-before.sha256 --quiet
git diff --quiet
git diff --cached --quiet
cp /work/source-before.sha256 /results/source-restored.sha256
echo XO016_SOURCE_RESTORED baseline_hashes_match=1
"
}

build_trace() {
  docker run --rm --platform "$PLATFORM" \
    -v "$VOLUME:/work" \
    -v "$HERE:/package:ro" \
    -v "$RESULTS_DIR:/results" \
    "$IMAGE" bash -lc '
set -euo pipefail
cd /work/xv6
git apply --check /package/xv6-kalloc-selftest.patch
git apply /package/xv6-kalloc-selftest.patch
git diff > /results/trace-applied.diff
make -j2
make fs.img
cp fs.img /work/fs.pristine
riscv64-unknown-elf-nm -n kernel/kernel > /results/kernel-symbols.txt
sha256sum kernel/kernel fs.img /work/fs.pristine > /results/trace-build-hashes.txt
echo XO016_TRACE_BUILD_OK
' 2>&1 | tee "$RESULTS_DIR/trace-build.log"
  return "${PIPESTATUS[0]}"
}

build_regression() {
  restore_originals || return 1
  docker run --rm --platform "$PLATFORM" \
    -v "$VOLUME:/work" \
    -v "$RESULTS_DIR:/results" \
    "$IMAGE" bash -lc '
set -euo pipefail
cd /work/xv6
make -j2
make fs.img
cp fs.img /work/fs.pristine
awk '\''
/quicktests\[\] = \{/ { group = "quick" }
/slowtests\[\] = \{/ { group = "slow" }
/^  \{[A-Za-z0-9_]+, "[A-Za-z0-9_]+"\},$/ {
  name = $0
  sub(/^  \{[^,]+, "/, "", name)
  sub(/"\},$/, "", name)
  print group ":" name
}
'\'' user/usertests.c > /results/test-inventory.txt
test "$(wc -l < /results/test-inventory.txt)" -eq 75
sha256sum kernel/kernel fs.img /work/fs.pristine > /results/regression-build-hashes.txt
echo XO016_REGRESSION_BUILD_OK
' 2>&1 | tee "$RESULTS_DIR/regression-build.log"
  return "${PIPESTATUS[0]}"
}

run_failures=0

if [ "$run_trace" -eq 1 ]; then
  if ! build_trace; then
    echo "[xo016] trace build failed; see $RESULTS_DIR/trace-build.log" >&2
    exit 1
  fi
  python3 "$HERE/qemu_session.py" trace \
    --image "$IMAGE" --platform "$PLATFORM" \
    --volume "$VOLUME" \
    --container "${CONTAINER_PREFIX}-trace" \
    --results "$RESULTS_DIR" \
    --boot-timeout "$BOOT_TIMEOUT"
  rc=$?
  echo "[xo016] trace driver rc=$rc"
  if [ "$rc" -ne 0 ]; then
    run_failures=$((run_failures + 1))
  fi
  if ! restore_originals 2>&1 | tee "$RESULTS_DIR/restore-after-trace.log"; then
    echo "[xo016] baseline restoration after trace failed" >&2
    exit 1
  fi
fi

if [ "$run_regression" -eq 1 ]; then
  if ! build_regression; then
    echo "[xo016] regression build failed; see $RESULTS_DIR/regression-build.log" >&2
    exit 1
  fi
  python3 "$HERE/qemu_session.py" regression \
    --image "$IMAGE" --platform "$PLATFORM" \
    --volume "$VOLUME" \
    --container "${CONTAINER_PREFIX}-regression" \
    --results "$RESULTS_DIR" \
    --test-timeout "$TEST_TIMEOUT" \
    --boot-timeout "$BOOT_TIMEOUT"
  rc=$?
  echo "[xo016] regression driver rc=$rc"
  if [ "$rc" -ne 0 ]; then
    run_failures=$((run_failures + 1))
  fi
fi

if [ -f "$RESULTS_DIR/trace.log" ] || [ -f "$RESULTS_DIR/usertests-cpus1.log" ]; then
  # verify_results.py splits the phase string itself.
  python3 "$HERE/verify_results.py" --results "$RESULTS_DIR" --phases "$PHASES"
  verify_rc=$?
  if [ "$verify_rc" -ne 0 ]; then
    run_failures=$((run_failures + 1))
  fi
fi

if [ "$run_failures" -ne 0 ]; then
  echo "[xo016] incomplete or failed phases: $run_failures" >&2
  exit 1
fi

echo "[xo016] selected phases completed; results: $RESULTS_DIR"
exit 0
