#!/usr/bin/env bash
# 复现「严格警告集全局灌给 Verilator 生成模型」的噪声规模。
# 在 geek-eda:ccache 容器内执行；clang 缺失时一次性 apt 引导（--rm 容器不持久化）。
# 口径固定：clean 变体 RTL，verilator --cc 生成到独立 Mdir，对生成的全部 *.cpp
# 统一加 -std=gnu++17 -Wall -Wextra -Wsign-conversion 编译，grep -c "warning:" 计数。
set -u
set -o pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
cd "$ROOT"

WARN_FLAGS="-std=gnu++17 -Wall -Wextra -Wsign-conversion"
MDIR="${MDIR:-/tmp/vg-strict-obj}"
OUT="${ROOT}/strict-global"
mkdir -p "$OUT"

if ! command -v clang++ >/dev/null 2>&1; then
    echo '$ command -v clang++ || (apt-get -qq update && apt-get install -y -qq clang)'
    apt-get -qq update && apt-get install -y -qq clang
fi

rm -rf "$MDIR"
mkdir -p "$MDIR"
verilator --cc rtl/clean/warn_demo.sv --top-module warn_demo -Wno-fatal --Mdir "$MDIR"
INC="-I/usr/share/verilator/include -I/usr/share/verilator/include/vltstd -I${MDIR}"

# 直接对落盘日志计数：外层块的 2>&1 已把编译 stderr 导入日志文件，
# 若在块内用管道接 grep，管道只能拿到空的 stdout（警告走 stderr），会误计为 0。
for cxx in g++ clang++; do
    tag=${cxx%%+*}
    log="$OUT/strict-global-${tag}.log"
    {
        echo "\$ for f in ${MDIR}/*.cpp; do ${cxx} ${WARN_FLAGS} <verilator includes> -c \"\$f\"; done"
        for f in "$MDIR"/*.cpp; do
            "$cxx" $WARN_FLAGS $INC -c "$f" -o "/tmp/sg-${tag}-$(basename "$f").o"
        done
    } >"$log" 2>&1
    count=$(grep -c 'warning:' "$log" || true)
    echo "# ${tag}_warning_count: ${count}" >>"$log"
    echo "${tag}: warning_count=${count}"
done
