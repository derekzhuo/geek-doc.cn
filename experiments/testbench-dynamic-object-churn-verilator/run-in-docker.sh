#!/usr/bin/env bash
# 宿主机入口：把实验目录复制进 geek-eda 容器的原生文件系统执行，
# 规避 bind mount 的 IO 噪声，跑完把 results/ 回收回宿主。
# 用法：CONTAINER=<容器名> bash run-in-docker.sh
set -euo pipefail

HOST_DIR=$(cd "$(dirname "$0")" && pwd)
IMAGE=geek-eda:ccache
DEST=/root/tb-churn-native

if [ -z "${CONTAINER:-}" ]; then
    CONTAINER=$(docker ps --format '{{.Names}}' | head -1)
fi
if [ -z "$CONTAINER" ]; then
    echo "no running container; start one: docker run -d --name geek-eda $IMAGE sleep infinity" >&2
    exit 1
fi
echo "using container: $CONTAINER"

docker exec "$CONTAINER" rm -rf "$DEST"
docker cp "$HOST_DIR"/. "$CONTAINER:$DEST"
docker exec "$CONTAINER" bash -lc "cd $DEST && bash run.sh"
docker cp "$CONTAINER:$DEST/results/." "$HOST_DIR/results/"
echo "results copied back to $HOST_DIR/results"
