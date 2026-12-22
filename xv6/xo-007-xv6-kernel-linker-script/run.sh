#!/usr/bin/env bash
set -uo pipefail

IMAGE="${IMAGE:-geek-eda:xv6}"
PLATFORM="${PLATFORM:-linux/amd64}"
EXPECTED_IMAGE_ID="${EXPECTED_IMAGE_ID:-sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c}"
SOURCE_COMMIT="${SOURCE_COMMIT:-fa2ddcb7ca87a77af579380a6eafd5aff163b44f}"
BOOT_TIMEOUT="${BOOT_TIMEOUT:-180}"
HERE="$(cd "$(dirname "$0")" && pwd)"
RESULTS_DIR="${RESULTS_DIR:-$HERE/results/local-1}"
VOLUME="${VOLUME:-xo007-xv6-$$}"
CONTAINER="${CONTAINER:-xo007-xv6-$$}"
KEEP_VOLUME="${KEEP_VOLUME:-0}"
OVERWRITE="${OVERWRITE:-0}"

mkdir -p "$RESULTS_DIR" || exit 2
RESULTS_DIR="$(cd "$RESULTS_DIR" && pwd)"

if [ "$OVERWRITE" != "1" ] && [ -e "$RESULTS_DIR/run1.log" ]; then
  echo "[xo007] $RESULTS_DIR/run1.log exists; choose a new RESULTS_DIR or set OVERWRITE=1" >&2
  exit 2
fi

if [ "$OVERWRITE" = "1" ]; then
  existing="$(find "$RESULTS_DIR" -maxdepth 1 -type f -print -quit 2>/dev/null)"
  if [ -n "$existing" ]; then
    archive="$RESULTS_DIR/attempts/$(date -u +%Y%m%dT%H%M%SZ)-$$"
    mkdir -p "$archive" || exit 2
    find "$RESULTS_DIR" -maxdepth 1 -type f -exec cp -a {} "$archive"/ \;
    echo "[xo007] previous top-level results archived to $archive"
  fi
fi

cleanup() {
  docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
  if [ "$KEEP_VOLUME" != "1" ]; then
    docker volume rm "$VOLUME" >/dev/null 2>&1 || true
  else
    echo "[xo007] kept Docker volume: $VOLUME"
  fi
}
trap cleanup EXIT

actual_image_id="$(docker image inspect "$IMAGE" --format '{{.Id}}' 2>/dev/null || true)"
if [ -z "$actual_image_id" ]; then
  echo "[xo007] image not available: $IMAGE" >&2
  exit 2
fi
if [ -n "$EXPECTED_IMAGE_ID" ] && [ "$actual_image_id" != "$EXPECTED_IMAGE_ID" ]; then
  echo "[xo007] image ID $actual_image_id does not match $EXPECTED_IMAGE_ID" >&2
  echo "[xo007] review the toolchain change, then set EXPECTED_IMAGE_ID= explicitly" >&2
  exit 2
fi

if [ "$OVERWRITE" != "1" ] || [ ! -s "$RESULTS_DIR/environment.log" ]; then
  {
    printf 'XO007_ENV_BEGIN\n'
    printf 'date_utc='; date -u '+%Y-%m-%dT%H:%M:%SZ'
    printf 'host_uname='; uname -srm
    printf 'docker='; docker version --format 'client={{.Client.Version}} server={{.Server.Version}}'
    printf 'image='; docker image inspect "$IMAGE" --format '{{.Id}} os={{.Os}} arch={{.Architecture}}'
    printf 'platform=%s\n' "$PLATFORM"
    printf 'source_commit_expected=%s\n' "$SOURCE_COMMIT"
    printf 'qemu_cpus=1 memory_mib=128 nographic=1\n'
    printf 'boot_timeout_seconds=%s\n' "$BOOT_TIMEOUT"
    printf '\n$ cat /opt/eda-golden-xv6.lock\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" cat /opt/eda-golden-xv6.lock
    printf '\n$ qemu-system-riscv64 --version\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" qemu-system-riscv64 --version | head -n 1
    printf '\n$ riscv64-unknown-elf-gcc --version\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" riscv64-unknown-elf-gcc --version | head -n 1
    printf '\n$ riscv64-unknown-elf-objdump --version\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" riscv64-unknown-elf-objdump --version | head -n 1
    printf 'XO007_ENV_END\n'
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
make clean >/dev/null
test \"\$(git rev-parse HEAD)\" = '$SOURCE_COMMIT'
git diff --quiet
git diff --cached --quiet
find kernel user mkfs -type f \\( -name '*.c' -o -name '*.h' -o -name '*.S' -o -name '*.ld' -o -name '*.pl' \\) -print0 |
  sort -z | xargs -0 sha256sum > /work/source-before.sha256
sha256sum Makefile >> /work/source-before.sha256
cp /work/source-before.sha256 /results/source-before.sha256
git rev-parse HEAD > /results/source-commit.txt
echo XO007_SOURCE_READY commit=\$(git rev-parse HEAD) files=\$(wc -l < /work/source-before.sha256)
" || exit 2

docker run --rm --platform "$PLATFORM" \
  -v "$VOLUME:/work" \
  -v "$RESULTS_DIR:/results" \
  "$IMAGE" bash -lc '
set -euo pipefail
cd /work/xv6
make -j2
make fs.img
cp kernel/kernel.ld /results/kernel.ld
riscv64-unknown-elf-objdump -h kernel/kernel > /results/objdump-sections.txt
riscv64-unknown-elf-readelf -h kernel/kernel > /results/readelf-header.txt
riscv64-unknown-elf-nm -n kernel/kernel > /results/nm-symbols.txt
riscv64-unknown-elf-readelf -l kernel/kernel > /results/readelf-program-headers.txt
riscv64-unknown-elf-objdump -d --start-address=0x80000000 --stop-address=0x8000001c kernel/kernel > /results/objdump-entry.txt
sha256sum kernel/kernel fs.img > /results/build-hashes.txt
echo XO007_BUILD_OK
' 2>&1 | tee "$RESULTS_DIR/build.log"
if [ "${PIPESTATUS[0]}" -ne 0 ]; then
  echo "[xo007] build or section capture failed; see $RESULTS_DIR/build.log" >&2
  exit 1
fi

python3 "$HERE/qemu_session.py" \
  --image "$IMAGE" --platform "$PLATFORM" \
  --volume "$VOLUME" --container "$CONTAINER" \
  --results "$RESULTS_DIR" \
  --boot-timeout "$BOOT_TIMEOUT"
qemu_rc=$?
echo "[xo007] qemu driver rc=$qemu_rc"
if [ "$qemu_rc" -ne 0 ]; then
  echo "[xo007] QEMU session incomplete; see $RESULTS_DIR/run1.log" >&2
  exit 1
fi

python3 "$HERE/verify_results.py" --results "$RESULTS_DIR"
verify_rc=$?
if [ "$verify_rc" -ne 0 ]; then
  echo "[xo007] verification failed; see $RESULTS_DIR/verified-summary.json" >&2
  exit 1
fi

echo "[xo007] completed; results: $RESULTS_DIR"
exit 0
