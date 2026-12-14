#!/usr/bin/env bash
# 固定版本 QEMU 11.1.2 的干净目录可重复构建，只构建 riscv64-softmmu 一个目标。
# 用法：bash build.sh [工作目录]；默认在脚本同级建 work/。
set -euo pipefail

QEMU_VERSION=11.1.2
TARBALL="qemu-${QEMU_VERSION}.tar.xz"
TARBALL_URL="https://download.qemu.org/${TARBALL}"
# 与 Homebrew homebrew-core 中 qemu 11.1.2 formula 公布的 sha256 一致
EXPECTED_SHA256="731b5681e4bb18be313231579b8efd0296c5b015fa36dc533874b639ba838016"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORKDIR="${1:-${SCRIPT_DIR}/work}"
JOBS="$( (sysctl -n hw.ncpu 2>/dev/null || nproc) )"

mkdir -p "${WORKDIR}"
cd "${WORKDIR}"

echo "===== 1. 构建环境快照 ====="
uname -a
if command -v sw_vers >/dev/null 2>&1; then sw_vers; fi
clang --version | head -2
echo "meson $(meson --version)"
echo "ninja $(ninja --version)"
pkg-config --modversion glib-2.0 | sed 's/^/glib-2.0 /'
pkg-config --modversion pixman-1 | sed 's/^/pixman-1 /'

echo "===== 2. 下载并校验源码包 ====="
if [ ! -f "${TARBALL}" ]; then
  curl -fSL --retry 2 -o "${TARBALL}" "${TARBALL_URL}"
fi
echo "${EXPECTED_SHA256}  ${TARBALL}" | shasum -a 256 -c -

echo "===== 3. 干净目录解包（先删旧树）====="
rm -rf "qemu-${QEMU_VERSION}" build install
tar xf "${TARBALL}"

echo "===== 4. 源码外 configure（仅 riscv64-softmmu）====="
cd "qemu-${QEMU_VERSION}"
mkdir build
cd build
../configure \
  --target-list=riscv64-softmmu \
  --disable-docs \
  --disable-werror \
  --prefix="${WORKDIR}/install"

echo "===== 5. ninja 并行构建（jobs=${JOBS}）====="
ninja -j"${JOBS}"

echo "===== 6. 版本对拍 ====="
BUILT_RAW="$(./qemu-system-riscv64 --version)"
BUILT_VERSION="${BUILT_RAW%%$'\n'*}"
echo "源码构建：${BUILT_VERSION}"
case "${BUILT_VERSION}" in
  *"version ${QEMU_VERSION}"*) echo "版本号与固定版本 ${QEMU_VERSION} 一致" ;;
  *) echo "版本对拍失败：期望含 version ${QEMU_VERSION}" >&2; exit 1 ;;
esac

if command -v qemu-system-riscv64 >/dev/null 2>&1; then
  SYSTEM_RAW="$(qemu-system-riscv64 --version)"
  echo "系统预装：${SYSTEM_RAW%%$'\n'*}"
fi

echo "===== GS-001 BUILD OK ====="
