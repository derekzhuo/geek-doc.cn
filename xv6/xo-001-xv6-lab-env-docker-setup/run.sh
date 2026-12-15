#!/usr/bin/env bash
set -euo pipefail

IMAGE="${IMAGE:-geek-eda:xv6}"
VOLUME="${VOLUME:-xv6-work}"
CONTAINER="${CONTAINER:-xo001-xv6-$$}"
HERE="$(cd "$(dirname "$0")" && pwd)"

cd "$HERE"
mkdir -p results

{
  printf '$ uname -srm\n'
  uname -srm
  printf '\n$ docker version --format ...\n'
  docker version --format 'client={{.Client.Version}} server={{.Server.Version}}'
  printf '\n$ docker image inspect geek-eda:xv6\n'
  docker image inspect "$IMAGE" --format 'image={{.Id}} os={{.Os}} arch={{.Architecture}}'
  printf '\n$ cat /opt/eda-golden-xv6.lock\n'
  docker run --rm "$IMAGE" cat /opt/eda-golden-xv6.lock
  printf '\n$ qemu-system-riscv64 --version\n'
  docker run --rm "$IMAGE" qemu-system-riscv64 --version | head -n 1
  printf '\n$ riscv64-unknown-elf-gcc --version\n'
  docker run --rm "$IMAGE" riscv64-unknown-elf-gcc --version | head -n 1
} | tee results/environment.log

docker volume create "$VOLUME" >/dev/null
python3 qemu_session.py \
  --image "$IMAGE" \
  --volume "$VOLUME" \
  --container "$CONTAINER" \
  --output results/qemu-session.log

printf '\nSession log: %s/results/qemu-session.log\n' "$HERE"
