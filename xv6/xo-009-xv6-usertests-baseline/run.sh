#!/usr/bin/env bash
set -u -o pipefail

IMAGE="${IMAGE:-geek-eda:xv6}"
CPUS_LIST="${CPUS_LIST:-1 2 4}"
TEST_TIMEOUT="${TEST_TIMEOUT:-1200}"
BOOT_TIMEOUT="${BOOT_TIMEOUT:-180}"
HERE="$(cd "$(dirname "$0")" && pwd)"
RESULTS_DIR="${RESULTS_DIR:-$HERE/results}"
VOLUME="${VOLUME:-xo009-xv6-$$}"
CONTAINER_PREFIX="${CONTAINER_PREFIX:-xo009-xv6-$$}"
KEEP_VOLUME="${KEEP_VOLUME:-0}"
SKIP_BUILD="${SKIP_BUILD:-0}"

mkdir -p "$RESULTS_DIR"
if [ -z "${RESULTS_DIR:-}" ] || [ "$RESULTS_DIR" = "/" ]; then
  echo "refusing to use an empty or root RESULTS_DIR" >&2
  exit 2
fi

cleanup() {
  local cpus
  for cpus in $CPUS_LIST; do
    docker rm -f "${CONTAINER_PREFIX}-cpu${cpus}" >/dev/null 2>&1 || true
  done
  if [ "$KEEP_VOLUME" != "1" ]; then
    docker volume rm "$VOLUME" >/dev/null 2>&1 || true
  else
    echo "[xo009] kept Docker volume: $VOLUME"
  fi
}
trap cleanup EXIT

{
  printf 'XO009_ENV_BEGIN\n'
  printf 'date_utc='; date -u '+%Y-%m-%dT%H:%M:%SZ'
  printf 'host_uname='; uname -srm
  printf 'docker='; docker version --format 'client={{.Client.Version}} server={{.Server.Version}}'
  printf 'image='; docker image inspect "$IMAGE" --format '{{.Id}} os={{.Os}} arch={{.Architecture}}'
  printf 'cpus_list=%s\n' "$CPUS_LIST"
  printf 'test_timeout_seconds=%s\n' "$TEST_TIMEOUT"
  printf 'boot_timeout_seconds=%s\n' "$BOOT_TIMEOUT"
  printf '\n$ cat /opt/eda-golden-xv6.lock\n'
  docker run --rm --platform linux/amd64 "$IMAGE" cat /opt/eda-golden-xv6.lock
  printf '\n$ qemu-system-riscv64 --version\n'
  docker run --rm --platform linux/amd64 "$IMAGE" qemu-system-riscv64 --version | head -n 1
  printf '\n$ riscv64-unknown-elf-gcc --version\n'
  docker run --rm --platform linux/amd64 "$IMAGE" riscv64-unknown-elf-gcc --version | head -n 1
  printf 'XO009_ENV_END\n'
} 2>&1 | tee "$RESULTS_DIR/environment.log"

if [ "$SKIP_BUILD" != "1" ]; then
  docker volume create "$VOLUME" >/dev/null
  docker run --rm --platform linux/amd64 \
    -v "$VOLUME:/work" \
    -v "$RESULTS_DIR:/results" \
    "$IMAGE" bash -lc '
set -euo pipefail
rm -rf /work/xo009-src
cp -a /opt/xv6 /work/xo009-src
cd /work/xo009-src
printf "\n$ git rev-parse HEAD\n"
git rev-parse HEAD
git diff --exit-code
printf "\n$ make clean\n"
make clean
printf "\n$ make\n"
make
printf "\n$ make fs.img\n"
make fs.img
cp fs.img /work/xo009-pristine-fs.img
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
printf "\n$ sha256sum kernel/kernel fs.img /work/xo009-pristine-fs.img\n"
sha256sum kernel/kernel fs.img /work/xo009-pristine-fs.img
printf "\n$ git diff --exit-code after build\n"
git diff --exit-code
printf "XO009_BUILD_OK\n"
' 2>&1 | tee "$RESULTS_DIR/build.log"
  build_rc=${PIPESTATUS[0]}
  if [ "$build_rc" -ne 0 ]; then
    echo "[xo009] build failed with status $build_rc" >&2
    exit "$build_rc"
  fi
else
  docker volume inspect "$VOLUME" >/dev/null
fi

run_failures=0
for cpus in $CPUS_LIST; do
  if [ -e "$RESULTS_DIR/cpus${cpus}.log" ] && [ "${OVERWRITE:-0}" != "1" ]; then
    echo "[xo009] $RESULTS_DIR/cpus${cpus}.log already exists; use a new RESULTS_DIR or OVERWRITE=1" >&2
    exit 2
  fi
  echo "[xo009] starting CPUS=$cpus"
  python3 "$HERE/qemu_usertests.py" \
    --cpus "$cpus" \
    --image "$IMAGE" \
    --volume "$VOLUME" \
    --container "${CONTAINER_PREFIX}-cpu${cpus}" \
    --results "$RESULTS_DIR" \
    --test-timeout "$TEST_TIMEOUT" \
    --boot-timeout "$BOOT_TIMEOUT"
  rc=$?
  echo "[xo009] CPUS=$cpus driver rc=$rc"
  if [ "$rc" -ne 0 ]; then
    run_failures=$((run_failures + 1))
  fi
done

python3 "$HERE/summarize.py" --results "$RESULTS_DIR" --cpus "$CPUS_LIST"
summary_rc=$?
if [ "$summary_rc" -ne 0 ]; then
  exit "$summary_rc"
fi

all_passed="$(python3 -c 'import json,sys; print(str(json.load(open(sys.argv[1]))["all_passed"]).lower())' "$RESULTS_DIR/summary.json")"
if [ "$run_failures" -ne 0 ] || [ "$all_passed" != "true" ]; then
  echo "[xo009] incomplete or failed runs: $run_failures; all_passed=$all_passed" >&2
  exit 1
fi

echo "[xo009] all runs passed; aggregate log: $RESULTS_DIR/run1.log"
exit 0
