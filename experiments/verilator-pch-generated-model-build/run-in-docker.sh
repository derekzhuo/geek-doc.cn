#!/usr/bin/env bash
# 宿主机入口：把实验目录复制进容器原生文件系统再构建运行，
# 避免 bind mount 的 IO 噪声污染计时；无论验证结果如何都把 results/ 拷回。
set -euo pipefail
cd "$(dirname "$0")"
IMAGE="${IMAGE:-geek-eda:ccache}"

docker run --rm -v "$PWD":/src -w /src "$IMAGE" bash -c '
    set -euo pipefail
    rm -rf /tmp/w && cp -r /src /tmp/w && cd /tmp/w
    chmod +x run.sh verify.sh
    rc=0
    bash run.sh || rc=1
    if [ "$rc" -eq 0 ]; then
      bash verify.sh | tee results/verify-run.log || rc=$?
    fi
    rm -rf /src/results && cp -r results /src/results
    exit $rc
'
