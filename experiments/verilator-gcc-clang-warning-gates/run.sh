#!/usr/bin/env bash
# 在 geek-eda:ccache 容器内执行（也可在装有同代工具链的 Linux 上直接跑）。
# 两层诊断分别记录：
#   层 1 Verilator elaboration：verilator --lint-only -Wall，与 C++ 编译器无关；
#   层 2 C++ 编译：手写 DPI 单元单独用严格警告选项编译，再作为 .o 交给 Verilator 链接。
set -u
set -o pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
cd "$ROOT"

IMAGE_NAME="${IMAGE_NAME:-geek-eda:ccache}"
WARN_FLAGS="-std=gnu++17 -Wall -Wextra -Wsign-conversion"
VERILATOR_INC="-I/usr/share/verilator/include -I/usr/share/verilator/include/vltstd"
VARIANTS=(broken fixed clean)
CXXES=(g++ clang++)

mkdir -p stage-logs build obj_dir
exec > >(tee run1.log) 2>&1

# ---------- 环境自检：clang 缺失时一次性 apt 引导（容器 --rm 不持久化） ----------
CLANG_BOOTSTRAP="preinstalled"
if ! command -v clang++ >/dev/null 2>&1; then
    echo '$ command -v clang++ || (apt-get -qq update && apt-get install -y -qq clang)'
    CLANG_BOOTSTRAP="apt-get install clang (one-shot, ephemeral container)"
    apt-get -qq update && apt-get install -y -qq clang
fi

# 可重复运行：先清产物，再写环境块（保证 env.log 不被清理步骤删掉）
echo '$ rm -rf obj_dir build stage-logs matrix.tsv && mkdir -p stage-logs build obj_dir'
rm -rf obj_dir build stage-logs matrix.tsv
mkdir -p stage-logs build obj_dir

# ---------- 环境块 ----------
{
    echo "# image: ${IMAGE_NAME}"
    echo "# date_utc: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "# clang_bootstrap: ${CLANG_BOOTSTRAP}"
    echo '# --- verilator --version ---'
    verilator --version
    echo '# --- g++ --version ---'
    g++ --version
    echo '# --- clang++ --version ---'
    clang++ --version
    echo '# --- uname -a ---'
    uname -a
} > stage-logs/env.log 2>&1
cat stage-logs/env.log

# ---------- 层 1：Verilator elaboration 诊断 ----------
for v in "${VARIANTS[@]}"; do
    {
        echo "\$ verilator --lint-only -Wall rtl/${v}/warn_demo.sv"
        verilator --lint-only -Wall "rtl/${v}/warn_demo.sv"
        rc=$?
        echo "# exit_code: ${rc}"
    } >"stage-logs/verilator-${v}.log" 2>&1
    echo "stage1 ${v}: exit_code=$(grep -o '# exit_code: .*' stage-logs/verilator-${v}.log)"
done

# ---------- 层 2：DPI 单元严格编译 + 模型链接 ----------
dpi_src_for() {
    if [[ "$1" == "broken" ]]; then echo "dpi/dpi_broken.cpp"; else echo "dpi/dpi_fixed.cpp"; fi
}

for v in "${VARIANTS[@]}"; do
    src=$(dpi_src_for "$v")
    for cxx in "${CXXES[@]}"; do
        tag=${cxx%%+*}
        obj="$ROOT/build/dpi-${v}-${tag}.o"

        # 严格警告诊断编译（不带 -Werror：保留警告但继续，诊断文本完整落盘）
        {
            echo "# image: ${IMAGE_NAME}"
            echo "# date_utc: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
            echo "\$ ${cxx} --version | head -1"
            "$cxx" --version | head -1
            echo "\$ ${cxx} ${WARN_FLAGS} ${VERILATOR_INC} -c ${src} -o build/dpi-${v}-${tag}.o"
            "$cxx" $WARN_FLAGS $VERILATOR_INC -c "$src" -o "$obj"
            rc=$?
            echo "# exit_code: ${rc}"
        } >"stage-logs/dpi-${v}-${tag}.log" 2>&1
        echo "stage2 dpi ${v} ${tag}: exit_code=$(grep -o '# exit_code: .*' stage-logs/dpi-${v}-${tag}.log)"

        # -Werror 门禁只对 broken 跑：同一警告升级为错误，验证 CI 拦截能力
        if [[ "$v" == "broken" ]]; then
            {
                echo "\$ ${cxx} ${WARN_FLAGS} -Werror ${VERILATOR_INC} -c ${src} -o build/dpi-werror-${tag}.o"
                "$cxx" $WARN_FLAGS -Werror $VERILATOR_INC -c "$src" -o "$ROOT/build/dpi-werror-${tag}.o"
                rc=$?
                echo "# exit_code: ${rc}"
            } >"stage-logs/dpi-werror-broken-${tag}.log" 2>&1
            echo "stage2 werror broken ${tag}: exit_code=$(grep -o '# exit_code: .*' stage-logs/dpi-werror-broken-${tag}.log)"
        fi

        # Verilator 生成模型并链接预编译 DPI 对象（模型侧沿用 Verilator 自带的精选警告集）
        m="obj_dir/${v}-${tag}"
        {
            echo "\$ verilator --cc rtl/${v}/warn_demo.sv --exe ${ROOT}/sim/tb.cpp ${obj} --top-module warn_demo -Mdir ${m} -Wno-fatal"
            verilator --cc "rtl/${v}/warn_demo.sv" --exe "$ROOT/sim/tb.cpp" "$obj" \
                --top-module warn_demo -Mdir "$m" -Wno-fatal
            rc1=$?
            echo "# verilator_codegen_exit_code: ${rc1}"
            echo "\$ make -C ${m} -f Vwarn_demo.mk CXX=${cxx}"
            make -C "$m" -f Vwarn_demo.mk CXX="$cxx"
            rc2=$?
            echo "# make_exit_code: ${rc2}"
            echo "\$ ./${m}/Vwarn_demo"
            "./${m}/Vwarn_demo"
            rc3=$?
            echo "# sim_exit_code: ${rc3}"
        } >"stage-logs/model-${v}-${tag}.log" 2>&1
        echo "stage2 model ${v} ${tag}: $(grep -o '# \(make\|sim\)_exit_code: .*' stage-logs/model-${v}-${tag}.log | tr '\n' ' ')"
    done
done

# ---------- 诊断矩阵 ----------
echo '$ bash gen-matrix.sh'
bash gen-matrix.sh

# ---------- 机械断言 ----------
echo '$ bash verify.sh'
bash verify.sh 2>&1 | tee stage-logs/verify.log
