#!/usr/bin/env bash
# Runs inside the xv6 container; the source tree is a disposable copy.
set -euo pipefail

EXPECTED_COMMIT="fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
SRC="/work/xo002-src"

printf '%s\n' '=== environment ==='
. /etc/os-release
printf 'os=%s %s\n' "$ID" "$VERSION_ID"
printf 'container_arch='; uname -m
make --version | head -1
riscv64-unknown-elf-gcc --version | head -1
qemu-system-riscv64 --version | head -1
gcc -dumpmachine

rm -rf "$SRC"
cp -a /opt/xv6 "$SRC"
cd "$SRC"

actual_commit="$(git rev-parse HEAD)"
printf 'xv6_commit=%s\n' "$actual_commit"
if [[ "$actual_commit" != "$EXPECTED_COMMIT" ]]; then
  printf 'expected xv6 commit %s\n' "$EXPECTED_COMMIT" >&2
  exit 1
fi

run() {
  printf '\n$'
  printf ' %q' "$@"
  printf '\n'
  "$@"
}

printf '\n=== clean and default build ===\n'
run make clean
run make

printf '\n=== user programs and disk image ===\n'
run make fs.img

printf '\n=== no-change incremental build ===\n'
run make

printf '\n=== artifacts and generated dependency files ===\n'
run ls -lh kernel/kernel fs.img mkfs/mkfs user/_ls
run riscv64-unknown-elf-objdump -f kernel/kernel
run riscv64-unknown-elf-objdump -f user/_ls
printf 'kernel_objects='; find kernel -maxdepth 1 -name '*.o' | wc -l
printf 'user_programs='; find user -maxdepth 1 -type f -name '_*' | wc -l
printf '\n$ sed -n "1,3p" kernel/console.d | cut -c1-220\n'
sed -n '1,3p' kernel/console.d | cut -c1-220
printf '\n$ sed -n "1,2p" user/ls.d | cut -c1-220\n'
sed -n '1,2p' user/ls.d | cut -c1-220

printf '\n=== touch kernel/console.c and run make ===\n'
run stat -c '%n %y' kernel/console.o kernel/kernel fs.img
run sha256sum kernel/kernel fs.img
run touch kernel/console.c
run make
run stat -c '%n %y' kernel/console.o kernel/kernel fs.img
printf '\n$ git status --short\n'
git status --short

printf '\n=== touch user/ls.c: default make then make fs.img ===\n'
run stat -c '%n %y' user/ls.o user/_ls fs.img
run touch user/ls.c
run make
run make fs.img
run stat -c '%n %y' user/ls.o user/_ls fs.img
printf '\n$ git diff --exit-code\n'
git diff --exit-code
printf 'git_diff_exit=0\n'
