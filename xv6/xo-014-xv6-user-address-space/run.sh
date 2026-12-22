#!/usr/bin/env bash
set -uo pipefail

IMAGE="${IMAGE:-geek-eda:xv6}"
PLATFORM="${PLATFORM:-linux/amd64}"
EXPECTED_IMAGE_ID="${EXPECTED_IMAGE_ID:-sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c}"
TEST_TIMEOUT="${TEST_TIMEOUT:-1200}"
BOOT_TIMEOUT="${BOOT_TIMEOUT:-180}"
PHASES="${PHASES:-trace regression}"
HERE="$(cd "$(dirname "$0")" && pwd)"
RESULTS_DIR="${RESULTS_DIR:-$HERE/results/local-1}"
VOLUME="${VOLUME:-xo014-xv6-$$}"
CONTAINER_PREFIX="${CONTAINER_PREFIX:-xo014-xv6-$$}"
KEEP_VOLUME="${KEEP_VOLUME:-0}"
OVERWRITE="${OVERWRITE:-0}"
ORIGINAL_FILES="Makefile kernel/defs.h kernel/exec.c kernel/sysproc.c kernel/vm.c"

mkdir -p "$RESULTS_DIR" || exit 2
RESULTS_DIR="$(cd "$RESULTS_DIR" && pwd)"
case " $PHASES " in
  *" trace "*) run_trace=1 ;;
  *) run_trace=0 ;;
esac
case " $PHASES " in
  *" regression "*) run_regression=1 ;;
  *) run_regression=0 ;;
esac
if [ "$run_trace" -eq 0 ] && [ "$run_regression" -eq 0 ]; then
  echo "PHASES must contain trace, regression, or both" >&2
  exit 2
fi

cleanup() {
  docker rm -f "${CONTAINER_PREFIX}-trace" >/dev/null 2>&1 || true
  docker rm -f "${CONTAINER_PREFIX}-regression" >/dev/null 2>&1 || true
  if [ "$KEEP_VOLUME" != "1" ]; then
    docker volume rm "$VOLUME" >/dev/null 2>&1 || true
  else
    echo "[xo014] kept Docker volume: $VOLUME"
  fi
}
trap cleanup EXIT

for phase in $PHASES; do
  if [ "$OVERWRITE" != "1" ] && [ -e "$RESULTS_DIR/${phase}.log" ]; then
    echo "[xo014] $RESULTS_DIR/${phase}.log already exists; use a new RESULTS_DIR or OVERWRITE=1" >&2
    exit 2
  fi
done
if [ "$run_regression" -eq 1 ] && [ "$OVERWRITE" != "1" ] && [ -e "$RESULTS_DIR/usertests-cpus1.log" ]; then
  echo "[xo014] usertests-cpus1.log already exists; use a new RESULTS_DIR or OVERWRITE=1" >&2
  exit 2
fi

actual_image_id="$(docker image inspect "$IMAGE" --format '{{.Id}}' 2>/dev/null || true)"
if [ -z "$actual_image_id" ]; then
  echo "[xo014] image not available: $IMAGE" >&2
  exit 2
fi
if [ -n "$EXPECTED_IMAGE_ID" ] && [ "$actual_image_id" != "$EXPECTED_IMAGE_ID" ]; then
  echo "[xo014] image ID $actual_image_id does not match $EXPECTED_IMAGE_ID" >&2
  echo "[xo014] set EXPECTED_IMAGE_ID= only after reviewing tool and source differences" >&2
  exit 2
fi

if [ ! -s "$RESULTS_DIR/environment.log" ] || [ "$OVERWRITE" = "1" ]; then
  {
    printf 'XO014_ENV_BEGIN\n'
    printf 'date_utc='; date -u '+%Y-%m-%dT%H:%M:%SZ'
    printf 'host_uname='; uname -srm
    printf 'docker='; docker version --format 'client={{.Client.Version}} server={{.Server.Version}}'
    printf 'image='; docker image inspect "$IMAGE" --format '{{.Id}} os={{.Os}} arch={{.Architecture}}'
    printf 'platform=%s\n' "$PLATFORM"
    printf 'qemu_cpus=1 memory_mib=128\n'
    printf 'test_timeout_seconds=%s\n' "$TEST_TIMEOUT"
    printf 'boot_timeout_seconds=%s\n' "$BOOT_TIMEOUT"
    printf '\n$ cat /opt/eda-golden-xv6.lock\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" cat /opt/eda-golden-xv6.lock
    printf '\n$ qemu-system-riscv64 --version\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" qemu-system-riscv64 --version | head -n 1
    printf '\n$ riscv64-unknown-elf-gcc --version\n'
    docker run --rm --platform "$PLATFORM" "$IMAGE" riscv64-unknown-elf-gcc --version | head -n 1
    printf 'XO014_ENV_END\n'
  } 2>&1 | tee "$RESULTS_DIR/environment.log"
fi

docker volume create "$VOLUME" >/dev/null || exit 2

docker run --rm --platform "$PLATFORM" \
  -v "$VOLUME:/work" \
  -v "$RESULTS_DIR:/results" \
  "$IMAGE" bash -lc '
set -euo pipefail
if [ ! -d /work/xv6 ]; then
  cp -a /opt/xv6 /work/xv6
fi
cd /work/xv6
if [ ! -f /work/xo014-original/kernel/vm.c ]; then
  test "$(git rev-parse HEAD)" = "fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
  git diff --quiet
  find kernel user mkfs -type f \( -name "*.c" -o -name "*.h" -o -name "*.S" -o -name "*.ld" \) -print0 |
    sort -z | xargs -0 sha256sum > /work/source-before.sha256
  sha256sum Makefile >> /work/source-before.sha256
  for file in Makefile kernel/defs.h kernel/exec.c kernel/sysproc.c kernel/vm.c; do
    mkdir -p "/work/xo014-original/$(dirname "$file")"
    cp "$file" "/work/xo014-original/$file"
  done
  echo XO014_SOURCE_COPIED
fi
cp /work/source-before.sha256 /results/source-before.sha256
' || exit 2

restore_originals() {
  for file in $ORIGINAL_FILES; do
    docker run --rm --platform "$PLATFORM" \
      -v "$VOLUME:/work" \
      "$IMAGE" bash -lc "
set -euo pipefail
cd /work/xv6
cp /work/xo014-original/$file $file
" || return 1
  done
  docker run --rm --platform "$PLATFORM" \
    -v "$VOLUME:/work" \
    "$IMAGE" bash -lc 'rm -f /work/xv6/user/xo014probe.c' || return 1
}

build_trace() {
  restore_originals || return 1
  docker run --rm --platform "$PLATFORM" \
    -v "$VOLUME:/work" \
    -v "$HERE:/package:ro" \
    -v "$RESULTS_DIR:/results" \
    "$IMAGE" bash -lc '
set -euo pipefail
cd /work/xv6
python3 /package/apply_unified_patch.py /work/xv6 /package/user-address-space.patch
cp /package/xo014probe.c user/xo014probe.c
make clean
make -j2
make fs.img
cp fs.img /work/fs.pristine
python3 /package/collect_elf.py /work/xv6 /results/elf-segments.json init sh xo014probe
riscv64-unknown-elf-readelf -lW user/_init user/_sh user/_xo014probe > /results/elf-program-headers.txt
riscv64-unknown-elf-nm -n kernel/kernel > /results/kernel-symbols.txt
sha256sum kernel/kernel fs.img /work/fs.pristine > /results/build-hashes.txt
echo XO014_TRACE_BUILD_OK
' 2>&1 | tee "$RESULTS_DIR/trace-build.log"
  return "${PIPESTATUS[0]}"
}

restore_and_build_regression() {
  restore_originals || return 1
  docker run --rm --platform "$PLATFORM" \
    -v "$VOLUME:/work" \
    -v "$RESULTS_DIR:/results" \
    "$IMAGE" bash -lc '
set -euo pipefail
cd /work/xv6
for file in Makefile kernel/defs.h kernel/exec.c kernel/sysproc.c kernel/vm.c; do
  cmp "$file" "/work/xo014-original/$file"
done
test ! -e user/xo014probe.c
sha256sum -c /work/source-before.sha256 --quiet
cp /work/source-before.sha256 /results/source-before.sha256
echo XO014_RESTORED_SOURCE_MATCHES_BASELINE
make clean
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
sha256sum kernel/kernel fs.img /work/fs.pristine > /results/regression-build-hashes.txt
echo XO014_REGRESSION_BUILD_OK
' 2>&1 | tee "$RESULTS_DIR/regression-build.log"
  return "${PIPESTATUS[0]}"
}

run_failures=0

if [ "$run_trace" -eq 1 ]; then
  if ! build_trace; then
    echo "[xo014] trace build failed" >&2
    exit 1
  fi
  python3 "$HERE/qemu_session.py" trace \
    --image "$IMAGE" --platform "$PLATFORM" \
    --volume "$VOLUME" \
    --container "${CONTAINER_PREFIX}-trace" \
    --results "$RESULTS_DIR" \
    --boot-timeout "$BOOT_TIMEOUT"
  rc=$?
  echo "[xo014] trace driver rc=$rc"
  if [ "$rc" -ne 0 ]; then
    run_failures=$((run_failures + 1))
  fi
fi

if [ "$run_regression" -eq 1 ]; then
  if ! restore_and_build_regression; then
    echo "[xo014] restored regression build failed" >&2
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
  echo "[xo014] regression driver rc=$rc"
  if [ "$rc" -ne 0 ]; then
    run_failures=$((run_failures + 1))
  fi
fi

if [ -s "$RESULTS_DIR/trace.log" ] || [ -s "$RESULTS_DIR/usertests-cpus1.log" ]; then
  python3 "$HERE/verify_results.py" --results "$RESULTS_DIR"
  verify_rc=$?
else
  verify_rc=0
fi
if [ "$verify_rc" -ne 0 ]; then
  run_failures=$((run_failures + 1))
fi

if [ "$run_failures" -ne 0 ]; then
  echo "[xo014] incomplete or failed phases: $run_failures" >&2
  exit 1
fi

echo "[xo014] selected phases completed; results: $RESULTS_DIR"
exit 0
