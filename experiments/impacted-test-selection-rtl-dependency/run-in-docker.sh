#!/usr/bin/env bash
# 在 geek-eda:ccache 黄金镜像里跑完整矩阵；源码 docker cp 进容器 /tmp/w，
# 避免 bind mount 的 IO 噪声，跑完把 results/ 拷回宿主机。
set -euo pipefail
cd "$(dirname "$0")"

IMAGE=${IMAGE:-geek-eda:ccache}
NAME=lc035-impacted-$$

cleanup() { docker rm -f "$NAME" >/dev/null 2>&1 || true; }
trap cleanup EXIT

docker run -d --name "$NAME" "$IMAGE" sleep 1800 >/dev/null
docker cp "$PWD" "$NAME":/tmp/w
docker exec -w /tmp/w "$NAME" bash -c '
  set -euo pipefail
  rm -rf build results
  chmod +x run.sh verify.sh sim/*.sh
  bash run.sh
  bash verify.sh
'
rm -rf results
docker cp "$NAME":/tmp/w/results "$PWD/results"
echo "results/ 已拷回 ./results"
