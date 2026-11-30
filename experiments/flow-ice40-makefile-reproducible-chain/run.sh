#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE="ice40-makefile-reproducible:local"
PLATFORM="${PLATFORM:-linux/amd64}"
BUILD_ARGS=()
if [[ "${1:-}" == "--no-cache" ]]; then
  BUILD_ARGS+=(--no-cache)
elif [[ -n "${1:-}" ]]; then
  printf '用法：bash run.sh [--no-cache]\n' >&2
  exit 2
fi

mkdir -p "$ROOT/results"
BUILD_LOG="$ROOT/results/image-build.log"
{
  printf 'command=bash run.sh %s\n' "${1:-}"
  printf 'date=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf 'host-toolchain=Dockerfile / ubuntu:24.04@sha256:fe81560990fae86dc4743202b2cb4d3df98d0bcf949173cecef15ce1127ef852 / %s\n' "$PLATFORM"
  printf '%s\n' '---'
} > "$BUILD_LOG"

set +e
docker build --platform "$PLATFORM" --progress=plain "${BUILD_ARGS[@]}" \
  --tag "$IMAGE" --file "$ROOT/Dockerfile" "$ROOT" >> "$BUILD_LOG" 2>&1
BUILD_STATUS=$?
set -e
if [[ "$BUILD_STATUS" -ne 0 ]]; then
  printf 'exit_status=%d\n' "$BUILD_STATUS" >> "$BUILD_LOG"
  printf '镜像构建失败，详见 %s\n' "$BUILD_LOG" >&2
  exit "$BUILD_STATUS"
fi
printf 'PASS: pinned Docker image build completed.\nexit_status=0\n' >> "$BUILD_LOG"

docker run --rm --platform "$PLATFORM" \
  --mount "type=bind,src=${ROOT},dst=/work" \
  --workdir /work \
  "$IMAGE" \
  bash ./verify.sh

printf '完整记录：%s/results/\n' "$ROOT"
