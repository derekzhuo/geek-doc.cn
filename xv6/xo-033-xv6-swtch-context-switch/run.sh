#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${OUT:-$HERE/results}"
IMAGE="${IMAGE:-geek-eda:xv6}"
PLATFORM="${PLATFORM:-linux/amd64}"
mkdir -p "$OUT"

{
  printf 'XO033_ENV_BEGIN\n'
  printf 'date_utc='; date -u '+%Y-%m-%dT%H:%M:%SZ'
  printf 'host_uname='; uname -srm
  printf 'docker='; docker version --format 'client={{.Client.Version}} server={{.Server.Version}}'
  printf 'image=%s\n' "$IMAGE"
  printf 'image_id='; docker image inspect "$IMAGE" --format '{{.Id}}'
  printf 'platform=%s\n' "$PLATFORM"
  printf 'source_commit=fa2ddcb7ca87a77af579380a6eafd5aff163b44f\n'
  printf 'commands=./run.sh && python3 verify_results.py results\n'
  printf 'qemu_machine=virt memory_mib=128 smp=1 display=none serial=pipe monitor=none gdbstub=-s\n'
  printf '\n=== container toolchain ===\n'
  docker run --rm --platform "$PLATFORM" "$IMAGE" bash -lc '
cat /opt/eda-golden-xv6.lock
printf "container_uname="; uname -srm
printf "python="; python3 --version
qemu-system-riscv64 --version | head -n 1
riscv64-unknown-elf-gcc --version | head -n 1
gdb-multiarch --version | head -n 1 | sed "s/^/gdb-multiarch=/"
printf "git_commit="; git -C /opt/xv6 rev-parse HEAD
printf "opt_xv6_git_diff_exit="; git -C /opt/xv6 diff --exit-code >/dev/null && echo 0 || echo 1
printf "opt_xv6_status_empty="; test -z "$(git -C /opt/xv6 status --porcelain)" && echo 1 || echo 0
'
  printf 'XO033_ENV_END\n'
} >"$OUT/environment.log"

docker run --rm --platform "$PLATFORM" \
  -v "$HERE:/pkg:ro" \
  -v "$OUT:/results" \
  "$IMAGE" bash /pkg/experiment.sh

{
  printf '$ ./run.sh && python3 verify_results.py results\n'
  python3 "$HERE/verify_results.py" "$OUT"
} | tee "$OUT/summary.log" | tee "$OUT/verification.log"
