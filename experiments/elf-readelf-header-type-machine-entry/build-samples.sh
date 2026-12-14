#!/usr/bin/env bash
# 构建 ER002 教程使用的 ELF 头三字段（e_type / e_machine / e_entry）样本集。
# 在 geek-eda:ccache 容器内运行（gcc 13.3.0 / GNU readelf 2.42）：
#   docker run --rm -v "$PWD":/exp -w /exp geek-eda:ccache bash build-samples.sh
# 真实 gcc 样本生成在临时目录，脚本结束后随容器销毁；本仓不保存任何二进制。
# 构造样本（AArch64/RISC-V/ET_CORE/自定义入口）只含 64 字节 ELF 头，
# 仅做静态读取，从未在任何架构上执行。
set -euo pipefail

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"

cat > hello.c <<'EOF'
int answer = 42;

int add(int a, int b) {
    return a + b;
}

int main(void) {
    return add(answer, 1) - 43;
}
EOF

# 一、真实 gcc 样本：四种来源覆盖 REL / EXEC / DYN
gcc -O2 -c hello.c -o hello.o
gcc -O2 hello.c -o hello-pie          # Ubuntu 默认 PIE，类型是 ET_DYN
gcc -O2 -no-pie hello.c -o hello-nopie  # 传统固定加载地址，类型是 ET_EXEC
gcc -O2 -shared -fPIC hello.c -o libhello.so

# 二、静态链接尝试：镜像若缺 libc.a 会失败，如实记录失败原因，不伪造结果
echo '===== static link attempt ====='
if gcc -static -O2 hello.c -o hello-static 2>static.err; then
    echo "gcc -static succeeded: hello-static"
    STATIC_SAMPLE=hello-static
else
    echo "gcc -static failed, reason below (recorded honestly, no static sample produced):"
    cat static.err
    STATIC_SAMPLE=""
fi

# 三、真实 ET_CORE 尝试：先看 core_pattern，再制造段错误
echo '===== real core dump attempt ====='
echo "kernel.core_pattern = $(cat /proc/sys/kernel/core_pattern)"
echo "ulimit -c before = $(ulimit -c)"
cat > crash.c <<'EOF'
int main(void) {
    volatile int *p = (int *)0;
    return *p;
}
EOF
gcc -O2 crash.c -o crash
ulimit -c unlimited || echo "ulimit -c unlimited refused"
echo "ulimit -c after = $(ulimit -c)"
set +e
./crash
crash_rc=$?
set -e
echo "crash program exit status = $crash_rc (139 = 128 + SIGSEGV)"
core_files=$(ls core* 2>/dev/null || true)
if [ -n "$core_files" ]; then
    echo "$core_files"
    CORE_SAMPLE=$(echo "$core_files" | head -1)
    echo "real core file produced: $CORE_SAMPLE"
else
    echo "no core file in working dir: environment intercepts core dumps, use constructed ET_CORE header instead"
    CORE_SAMPLE=""
fi

# 四、构造样本：镜像没有 AArch64/RISC-V 交叉工具链，按规范手工拼 ELF64 头
python3 /exp/gen_elf64_header.py rel aarch64 0x0 le crafted-aarch64.rel
python3 /exp/gen_elf64_header.py rel riscv   0x0 le crafted-riscv.rel
# ET_CORE 头样本（无 note 段、无任何载荷，仅表达 e_type=4 的头部编码）
python3 /exp/gen_elf64_header.py core x86_64 0x0 le crafted-core
# 带自定义入口的 ET_EXEC 头样本：观察 e_entry 的 8 字节小端编码
python3 /exp/gen_elf64_header.py exec x86_64 0x4010ab le crafted-exec-entry

echo '===== tool versions ====='
readelf --version | head -1
gcc --version | head -1
uname -s -m

SAMPLES="hello.o hello-pie hello-nopie libhello.so"
[ -n "$STATIC_SAMPLE" ] && SAMPLES="$SAMPLES $STATIC_SAMPLE"
[ -n "$CORE_SAMPLE" ] && SAMPLES="$SAMPLES $CORE_SAMPLE"
SAMPLES="$SAMPLES crafted-aarch64.rel crafted-riscv.rel crafted-core crafted-exec-entry"

for f in $SAMPLES; do
    echo "===== $f ====="
    sha256sum "$f"
    # 镜像未携带 xxd/hexdump，用 POSIX 标配 od 输出前 64 字节（正好覆盖整个 ELF64 头）
    od -A x -t x1z -v -N 64 "$f"
    readelf -h "$f" || true
done

# 五、入口地址不是 main 的直接证据：传统 ET_EXEC 上 Entry 等于 _start 而非 main
echo '===== entry vs _start vs main (hello-nopie, ET_EXEC) ====='
readelf -h hello-nopie | sed -n '1,15p'
echo '--- nm: _start 与 main 的符号地址 ---'
nm hello-nopie | grep -Ew '_start|main'
echo '--- objdump -d 反汇编入口处前 8 条指令 ---'
objdump -d hello-nopie | sed -n '/<_start>:/,/ret/p' | head -12

echo '===== entry of PIE sample (hello-pie, ET_DYN) ====='
readelf -h hello-pie | grep -E 'Type:|Entry point address:'
nm hello-pie | grep -Ew '_start|main'
