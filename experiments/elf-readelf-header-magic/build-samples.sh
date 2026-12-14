#!/usr/bin/env bash
# 构建 ER001 教程使用的 ELF 头部样本集，并做 xxd / readelf 对照。
# 在 geek-eda:ccache 容器内运行（gcc 13.3.0 / GNU readelf 2.42）：
#   docker run --rm -v "$PWD":/exp -w /exp geek-eda:ccache bash build-samples.sh
# 样本全部生成在临时目录，脚本结束后目录随容器销毁；本仓不保存任何二进制。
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

# a. 原生 ELF64 三类样本
gcc -O2 hello.c -o hello-exec
gcc -c -O2 hello.c -o hello.o
gcc -shared -fPIC -O2 hello.c -o libhello.so

# b. ELF32 可重定位目标（只需 -c 编译，无需 32 位 crt/库）
gcc -m32 -c hello.c -o hello32.o

# c. 手工构造的最小 ELF32 头：先小端验证生成器，再翻转大端
python3 /exp/gen_elf_ident_sample.py le crafted-le32.o
python3 /exp/gen_elf_ident_sample.py be crafted-be32.o

echo '===== tool versions ====='
readelf --version | head -1
gcc --version | head -1
uname -s -m

for f in hello-exec hello.o libhello.so hello32.o crafted-le32.o crafted-be32.o; do
    echo "===== $f ====="
    sha256sum "$f"
    # 该镜像未携带 xxd/hexdump，用 POSIX 自带的 od 输出等价的规范十六进制+ASCII 转储；
    # 在装有 xxd 的发行版上可替换为：xxd -l 64 "$f"
    od -A x -t x1z -v -N 64 "$f"
    readelf -h "$f" || true
done
