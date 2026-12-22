#!/usr/bin/env bash
# xv6 构建失败排查：三组「现象 → 根因 → 修复」对照实验
# 在 geek-eda:xv6 容器内运行；默认以本目录为实验包根目录。
set -u

PKG_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC_DIR="$PKG_DIR/xv6-src"
OUT_DIR="$PKG_DIR/results"
WORK=/work/xo-010-xv6
MINPATH=/tmp/xo-010-minpath
NORMAL_PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

QEMU_COMMON='qemu-system-riscv64 -machine virt -bios none -kernel kernel/kernel -m 128M -smp 1 -nographic -global virtio-mmio.force-legacy=false'
QEMU_OK="$QEMU_COMMON -drive file=fs.img,if=none,format=raw,id=x0 -device virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0"
QEMU_BAD_MACHINE='qemu-system-riscv64 -machine none -bios none -kernel kernel/kernel -m 128M -smp 1 -nographic -global virtio-mmio.force-legacy=false'
QEMU_BAD_DRIVE="$QEMU_COMMON -drive file=fs.img,if=virtio"
QEMU_IN='(sleep 2; printf "ls\n"; sleep 2) | timeout 10'

mkdir -p "$OUT_DIR"
rm -rf "$WORK" "$MINPATH"
cp -a "$SRC_DIR" "$WORK"
cd "$WORK" || exit 1

capture() {
  local log="$1"; shift
  local rc
  {
    printf '$ %s\n' "$*"
    "$@" 2>&1
    rc=$?
    printf '[exit=%d]\n' "$rc"
  } | tee "$OUT_DIR/$log"
}

capture_sh() {
  local log="$1"; local cmd="$2"
  local rc
  {
    printf '$ %s\n' "$cmd"
    bash -lc "$cmd" 2>&1
    rc=$?
    printf '[exit=%d]\n' "$rc"
  } | tee "$OUT_DIR/$log"
}

echo '=== 0. 基线：干净构建并进入 xv6 shell ==='
capture_sh run0-baseline.log 'make clean && make kernel/kernel fs.img CPUS=1'
capture_sh run0-boot.log "$QEMU_IN $QEMU_OK"

echo '=== 1. 工具链缺失：从 PATH 移除 riscv 交叉工具链 ==='
mkdir -p "$MINPATH"
for t in make sh bash gcc perl sed grep awk expr head bc cat rm cp ls env tee; do
  ln -sf "/usr/bin/$t" "$MINPATH/$t"
done
make clean >/dev/null 2>&1
capture fail-path.log env -i PATH="$MINPATH" HOME=/root make CPUS=1
{
  printf '$ %s\n' "env -i PATH=$MINPATH HOME=/root make TOOLPREFIX=riscv64-unknown-elf- CPUS=1"
  env -i PATH="$MINPATH" HOME=/root make TOOLPREFIX=riscv64-unknown-elf- CPUS=1 2>&1
  printf '[exit=%d]\n' "$?"
} | tee -a "$OUT_DIR/fail-path.log"
capture_sh fix-path.log "env PATH=$NORMAL_PATH make clean && env PATH=$NORMAL_PATH make kernel/kernel fs.img CPUS=1"

echo '=== 2. ABI / C 标准不匹配：rv32g + ilp32 与 -std=c99 ==='
capture_sh fail-abi.log 'make clean && make CFLAGS="-Wall -Werror -Wno-unknown-attributes -O -fno-omit-frame-pointer -ggdb -gdwarf-2 -march=rv32g -mabi=ilp32 -std=gnu99 -MD -mcmodel=medany -ffreestanding -fno-common -nostdlib -I." CPUS=1'
{
  printf '$ %s\n' 'riscv64-unknown-elf-gcc -march=rv32g -mabi=ilp32 -O -ffreestanding -fno-common -nostdlib -I. -c -o /tmp/start32.o kernel/start.c'
  riscv64-unknown-elf-gcc -march=rv32g -mabi=ilp32 -O -ffreestanding -fno-common -nostdlib -I. -c -o /tmp/start32.o kernel/start.c 2>&1
  printf '[exit=%d]\n' "$?"
  printf '$ %s\n' 'riscv64-unknown-elf-ld -z max-page-size=4096 -T kernel/kernel.ld -o /tmp/kernel-abi-test kernel/entry.o /tmp/start32.o'
  riscv64-unknown-elf-ld -z max-page-size=4096 -T kernel/kernel.ld -o /tmp/kernel-abi-test kernel/entry.o /tmp/start32.o 2>&1
  printf '[exit=%d]\n' "$?"
} | tee -a "$OUT_DIR/fail-abi.log"
capture_sh fail-cstd.log 'make clean && make CFLAGS="-Wall -Werror -Wno-unknown-attributes -O -fno-omit-frame-pointer -ggdb -gdwarf-2 -march=rv64gc -std=c99 -MD -mcmodel=medany -ffreestanding -fno-common -nostdlib -I." CPUS=1'
capture_sh fix-abi.log 'make clean && make kernel/kernel fs.img CPUS=1'

echo '=== 3. QEMU 选项变更：-machine none 与旧式 -drive if=virtio ==='
capture_sh fail-qemu.log "timeout 5 $QEMU_BAD_MACHINE"
{
  printf '$ %s\n' "$QEMU_IN $QEMU_BAD_DRIVE"
  bash -lc "$QEMU_IN $QEMU_BAD_DRIVE" 2>&1
  printf '[exit=%d]\n' "$?"
} | tee -a "$OUT_DIR/fail-qemu.log"
capture_sh fix-qemu.log "$QEMU_IN $QEMU_OK"

echo '=== 完成：日志写入 '"$OUT_DIR"' ==='
