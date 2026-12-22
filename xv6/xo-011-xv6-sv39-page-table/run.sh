#!/usr/bin/env bash
set -uo pipefail

IMAGE="${IMAGE:-geek-eda:xv6}"
EXPECTED_IMAGE_ID="${EXPECTED_IMAGE_ID:-sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c}"
SOURCE_COMMIT="${SOURCE_COMMIT:-fa2ddcb7ca87a77af579380a6eafd5aff163b44f}"
PLATFORM="${PLATFORM:-linux/amd64}"
BOOT_TIMEOUT="${BOOT_TIMEOUT:-180}"
STEP_TIMEOUT="${STEP_TIMEOUT:-30}"
HERE="$(cd "$(dirname "$0")" && pwd)"
RESULTS_DIR="${RESULTS_DIR:-$HERE/results/local-1}"
VOLUME="${VOLUME:-xo011-xv6-$$}"
KEEP_VOLUME="${KEEP_VOLUME:-0}"
OVERWRITE="${OVERWRITE:-0}"

mkdir -p "$RESULTS_DIR" || exit 2
RESULTS_DIR="$(cd "$RESULTS_DIR" && pwd)"

if [ "$OVERWRITE" != "1" ] && [ -e "$RESULTS_DIR/run1.log" ]; then
  echo "[xo011] $RESULTS_DIR/run1.log exists; choose a new RESULTS_DIR or set OVERWRITE=1" >&2
  exit 2
fi

if [ "$OVERWRITE" = "1" ]; then
  existing="$(find "$RESULTS_DIR" -maxdepth 1 -type f -print -quit 2>/dev/null)"
  if [ -n "$existing" ]; then
    archive="$RESULTS_DIR/attempts/$(date -u +%Y%m%dT%H%M%SZ)-$$"
    mkdir -p "$archive" || exit 2
    find "$RESULTS_DIR" -maxdepth 1 -type f -exec cp -a {} "$archive"/ \;
    echo "[xo011] previous top-level results archived to $archive"
  fi
fi

cleanup() {
  if [ "$KEEP_VOLUME" != "1" ]; then
    docker volume rm "$VOLUME" >/dev/null 2>&1 || true
  else
    echo "[xo011] kept Docker volume: $VOLUME"
  fi
}
trap cleanup EXIT

actual_image_id="$(docker image inspect "$IMAGE" --format '{{.Id}}' 2>/dev/null || true)"
if [ -z "$actual_image_id" ]; then
  echo "[xo011] image not available: $IMAGE" >&2
  exit 2
fi
if [ -n "$EXPECTED_IMAGE_ID" ] && [ "$actual_image_id" != "$EXPECTED_IMAGE_ID" ]; then
  echo "[xo011] image ID $actual_image_id does not match $EXPECTED_IMAGE_ID" >&2
  exit 2
fi

if [ ! -s "$RESULTS_DIR/environment.log" ]; then
  {
    printf 'XO011_ENV_BEGIN\n'
    printf 'date_utc='; date -u '+%Y-%m-%dT%H:%M:%SZ'
    printf 'host_uname='; uname -srm
    printf 'docker='; docker version --format 'client={{.Client.Version}} server={{.Server.Version}}'
    printf 'image='; docker image inspect "$IMAGE" --format '{{.Id}} os={{.Os}} arch={{.Architecture}}'
    printf 'platform=%s\n' "$PLATFORM"
    printf 'source_commit_expected=%s\n' "$SOURCE_COMMIT"
    printf 'qemu_flags=machine virt -bios none -m 128M -smp 1 -nographic -s\n'
    printf 'serial_input=ls\\n\n'
    printf 'boot_timeout_seconds=%s step_timeout_seconds=%s\n' "$BOOT_TIMEOUT" "$STEP_TIMEOUT"
    printf '\n$ cat /opt/eda-golden-xv6.lock\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" cat /opt/eda-golden-xv6.lock || true
    printf '\n$ qemu-system-riscv64 --version\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" qemu-system-riscv64 --version | head -n 1
    printf '\n$ riscv64-unknown-elf-gcc --version\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" riscv64-unknown-elf-gcc --version | head -n 1
    printf '\n$ gdb-multiarch --version\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" gdb-multiarch --version | head -n 1
    printf '\n$ python3 --version\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" python3 --version
    printf 'XO011_ENV_END\n'
  } 2>&1 | tee "$RESULTS_DIR/environment.log"
fi

docker volume create "$VOLUME" >/dev/null || exit 2

docker run --rm --platform "$PLATFORM" \
  -e SOURCE_COMMIT="$SOURCE_COMMIT" \
  -v "$VOLUME:/work" \
  -v "$RESULTS_DIR:/results" \
  "$IMAGE" bash -lc '
set -euo pipefail
if [ ! -d /work/xv6 ]; then
  cp -a /opt/xv6 /work/xv6
fi
cd /work/xv6
test "$(git rev-parse HEAD)" = "$SOURCE_COMMIT"
git diff --quiet
git diff --cached --quiet
make clean >/dev/null
git ls-files -z -- kernel user mkfs Makefile | xargs -0 sha256sum | sort -k2 > /work/source-before.sha256
cp /work/source-before.sha256 /results/source-before.sha256
git rev-parse HEAD > /results/source-commit.txt
echo XO011_SOURCE_READY commit=$(git rev-parse HEAD) files=$(wc -l < /work/source-before.sha256)
' 2>&1 | tee "$RESULTS_DIR/source-prep.log"
if [ "${PIPESTATUS[0]}" -ne 0 ]; then
  echo "[xo011] source preparation failed" >&2
  exit 1
fi

docker run --rm --platform "$PLATFORM" \
  -v "$VOLUME:/work" \
  -v "$RESULTS_DIR:/results" \
  "$IMAGE" bash -lc '
set -euo pipefail
cd /work/xv6
make -j2
make fs.img
cp fs.img /work/fs.pristine
sha256sum kernel/kernel fs.img /work/fs.pristine > /results/build-hashes.txt
echo XO011_BUILD_OK
' 2>&1 | tee "$RESULTS_DIR/build.log"
if [ "${PIPESTATUS[0]}" -ne 0 ]; then
  echo "[xo011] build failed; see $RESULTS_DIR/build.log" >&2
  exit 1
fi

docker run --rm --platform "$PLATFORM" \
  -v "$VOLUME:/work" \
  -v "$HERE:/package:ro" \
  -v "$RESULTS_DIR:/results" \
  "$IMAGE" bash -lc "
set -euo pipefail
cp /work/fs.pristine /work/xv6/fs.img
cd /work/xv6
python3 /package/gdb_walk_session.py --work /work/xv6 --results /results --boot-timeout $BOOT_TIMEOUT --step-timeout $STEP_TIMEOUT
" 2>&1 | tee "$RESULTS_DIR/session-driver.log"
if [ "${PIPESTATUS[0]}" -ne 0 ]; then
  echo "[xo011] gdb session failed; see $RESULTS_DIR/run1.log" >&2
  exit 1
fi

docker run --rm --platform "$PLATFORM" \
  -e SOURCE_COMMIT="$SOURCE_COMMIT" \
  -v "$VOLUME:/work" \
  -v "$RESULTS_DIR:/results" \
  "$IMAGE" bash -lc '
set -euo pipefail
cd /work/xv6
git ls-files -z -- kernel user mkfs Makefile | xargs -0 sha256sum | sort -k2 > /work/source-after.sha256
cp /work/source-after.sha256 /results/source-after.sha256
git status --porcelain > /results/source-status-after.txt
git diff > /results/source-after.diff
echo XO011_SOURCE_AFTER commit=$(git rev-parse HEAD)
' 2>&1 | tee "$RESULTS_DIR/source-after-check.log"
if [ "${PIPESTATUS[0]}" -ne 0 ]; then
  echo "[xo011] source-after check failed" >&2
  exit 1
fi
if ! cmp -s "$RESULTS_DIR/source-before.sha256" "$RESULTS_DIR/source-after.sha256"; then
  echo "[xo011] source hashes changed during the session" >&2
  exit 1
fi

(cd "$RESULTS_DIR" && python3 "$HERE/handwalk.py" \
  --observations gdbwalk-observations.json \
  --out handwalk.log \
  --json handwalk.json >/dev/null)
hand_rc=$?

python3 "$HERE/verify_results.py" --results "$RESULTS_DIR" 2>&1 | tee "$RESULTS_DIR/verify.log"
verify_rc=${PIPESTATUS[0]}

if [ "$hand_rc" -ne 0 ] || [ "$verify_rc" -ne 0 ]; then
  echo "[xo011] verification failed (handwalk rc=$hand_rc verify rc=$verify_rc)" >&2
  exit 1
fi

echo "[xo011] completed; results: $RESULTS_DIR"
exit 0
