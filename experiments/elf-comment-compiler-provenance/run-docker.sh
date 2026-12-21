#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"
mkdir -p .clang-input results
trap 'rm -rf "$ROOT/.clang-input"' EXIT

CLANG_IMAGE="${CLANG_IMAGE:-openroad/ubuntu22.04:latest}"
GNU_IMAGE="${GNU_IMAGE:-geek-eda:ccache}"

for image in "$CLANG_IMAGE" "$GNU_IMAGE"; do
    if ! docker image inspect "$image" >/dev/null 2>&1; then
        printf 'required local Docker image is unavailable: %s\n' "$image" >&2
        printf 'pull or build it first; this script does not download images\n' >&2
        exit 1
    fi
done

exec > >(tee "$ROOT/results/run1.log") 2>&1

printf 'ELF .comment experiment: Clang object plus GNU link and readelf analysis\n'
printf 'Orchestration date (UTC): '
date -u '+%Y-%m-%d %H:%M:%S'

printf '\n$ docker run --rm -v "$PWD":/exp -w /exp %s bash clang-build.sh\n' "$CLANG_IMAGE"
docker run --rm \
    -v "$ROOT":/exp \
    -w /exp \
    "$CLANG_IMAGE" \
    bash clang-build.sh

printf '\n$ docker run --rm -v "$PWD":/exp -w /exp -e EXTERNAL_LOG=1 -e LINUX_IN_CONTAINER=1 %s bash run.sh --clang-object /exp/.clang-input/clang-prebuilt.o\n' "$GNU_IMAGE"
docker run --rm \
    -v "$ROOT":/exp \
    -w /exp \
    -e EXTERNAL_LOG=1 \
    -e LINUX_IN_CONTAINER=1 \
    "$GNU_IMAGE" \
    bash run.sh --clang-object /exp/.clang-input/clang-prebuilt.o
