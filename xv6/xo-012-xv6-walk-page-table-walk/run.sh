#!/usr/bin/env bash
set -uo pipefail

IMAGE="${IMAGE:-geek-eda:xv6}"
PLATFORM="${PLATFORM:-linux/amd64}"
TEST_TIMEOUT="${TEST_TIMEOUT:-1200}"
BOOT_TIMEOUT="${BOOT_TIMEOUT:-180}"
PHASES="${PHASES:-trace regression}"
HERE="$(cd "$(dirname "$0")" && pwd)"
RESULTS_DIR="${RESULTS_DIR:-$HERE/results}"
VOLUME="${VOLUME:-xo012-xv6-$$}"
CONTAINER_PREFIX="${CONTAINER_PREFIX:-xo012-xv6-$$}"
KEEP_VOLUME="${KEEP_VOLUME:-0}"
OVERWRITE="${OVERWRITE:-0}"

mkdir -p "$RESULTS_DIR" || exit 2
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
    echo "[xo012] kept Docker volume: $VOLUME"
  fi
}
trap cleanup EXIT

for phase in $PHASES; do
  if [ "$OVERWRITE" != "1" ] && [ -e "$RESULTS_DIR/${phase}.log" ]; then
    echo "[xo012] $RESULTS_DIR/${phase}.log already exists; use a new RESULTS_DIR or OVERWRITE=1" >&2
    exit 2
  fi
done
if [ "$run_regression" -eq 1 ] && [ "$OVERWRITE" != "1" ] && [ -e "$RESULTS_DIR/usertests-cpus1.log" ]; then
  echo "[xo012] usertests-cpus1.log already exists; use a new RESULTS_DIR or OVERWRITE=1" >&2
  exit 2
fi

if [ ! -s "$RESULTS_DIR/environment.log" ] || [ "$OVERWRITE" = "1" ]; then
  {
    printf 'XO012_ENV_BEGIN\n'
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
    printf 'XO012_ENV_END\n'
  } 2>&1 | tee "$RESULTS_DIR/environment.log"
fi

docker volume create "$VOLUME" >/dev/null || exit 2

docker run --rm --platform "$PLATFORM" \
  -v "$VOLUME:/work" \
  "$IMAGE" bash -lc '
set -euo pipefail
if [ ! -d /work/xv6 ]; then
  cp -a /opt/xv6 /work/xv6
  cd /work/xv6
  find kernel user mkfs -type f \( -name "*.c" -o -name "*.h" -o -name "*.S" -o -name "*.ld" \) -print0 |
    sort -z | xargs -0 sha256sum > /work/source-before.sha256
  sha256sum Makefile >> /work/source-before.sha256
  cp kernel/vm.c /work/vm.c.orig
  echo XO012_SOURCE_COPIED
fi
' || exit 2

build_trace() {
  docker run --rm --platform "$PLATFORM" \
    -v "$VOLUME:/work" \
    -v "$HERE:/package:ro" \
    -v "$RESULTS_DIR:/results" \
    "$IMAGE" bash -lc '
set -euo pipefail
cd /work/xv6
cp /work/vm.c.orig kernel/vm.c
python3 /package/apply_unified_patch.py /work/xv6 /package/walk-trace.patch
make clean
make -j2
make fs.img
cp fs.img /work/fs.pristine
sha256sum kernel/kernel fs.img /work/fs.pristine
cp kernel/kernel /work/kernel-trace.elf
echo XO012_TRACE_BUILD_OK
' 2>&1 | tee "$RESULTS_DIR/trace-build.log"
  return "${PIPESTATUS[0]}"
}

restore_and_build_regression() {
  docker run --rm --platform "$PLATFORM" \
    -v "$VOLUME:/work" \
    -v "$RESULTS_DIR:/results" \
    "$IMAGE" bash -lc '
set -euo pipefail
cd /work/xv6
cp /work/vm.c.orig kernel/vm.c
cmp kernel/vm.c /work/vm.c.orig
sha256sum -c /work/source-before.sha256 --quiet
cp /work/source-before.sha256 /results/source-before.sha256
echo XO012_RESTORED_SOURCE_MATCHES_BASELINE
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
sha256sum kernel/kernel fs.img /work/fs.pristine
echo XO012_REGRESSION_BUILD_OK
' 2>&1 | tee "$RESULTS_DIR/regression-build.log"
  return "${PIPESTATUS[0]}"
}

run_failures=0

if [ "$run_trace" -eq 1 ]; then
  if ! build_trace; then
    echo "[xo012] trace build failed" >&2
    exit 1
  fi
  python3 "$HERE/qemu_session.py" trace \
    --image "$IMAGE" --platform "$PLATFORM" \
    --volume "$VOLUME" \
    --container "${CONTAINER_PREFIX}-trace" \
    --results "$RESULTS_DIR" \
    --boot-timeout "$BOOT_TIMEOUT"
  rc=$?
  echo "[xo012] trace driver rc=$rc"
  if [ "$rc" -ne 0 ]; then
    run_failures=$((run_failures + 1))
  else
    docker run --rm --platform "$PLATFORM" \
      -v "$VOLUME:/work" \
      -v "$RESULTS_DIR:/results" \
      "$IMAGE" bash -lc '
set -euo pipefail
cd /work/xv6
: > /results/callers.log
for ra in $(sed -n "s/.* ra=\([0-9a-f][0-9a-f]*\).*/\1/p" /results/trace.log | sort -u); do
  printf "ra=0x%s\n" "$ra" >> /results/callers.log
  riscv64-unknown-elf-addr2line -e /work/kernel-trace.elf -f -i "0x$ra" >> /results/callers.log
done
cat /results/callers.log
' 2>&1 | tee "$RESULTS_DIR/callers-build.log"
  fi
fi

if [ "$run_regression" -eq 1 ]; then
  if ! restore_and_build_regression; then
    echo "[xo012] restored regression build failed" >&2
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
  echo "[xo012] regression driver rc=$rc"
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
  echo "[xo012] incomplete or failed phases: $run_failures" >&2
  exit 1
fi

echo "[xo012] selected phases completed; results: $RESULTS_DIR"
exit 0
