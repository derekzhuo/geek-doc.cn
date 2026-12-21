#!/usr/bin/env bash
set -euo pipefail

cd /exp
echo "================ RISCV64 / XV6 GOLDEN IMAGE ================"
echo "-- date (UTC) / host machine; target is RISC-V --"
date -u '+%Y-%m-%dT%H:%M:%SZ'
uname -m
echo "-- tool versions --"
riscv64-unknown-elf-gcc --version | awk 'NR == 1'
riscv64-unknown-elf-readelf --version | awk 'NR == 1'
riscv64-unknown-elf-gcc -dumpmachine
python3 --version
if command -v clang >/dev/null 2>&1; then
  clang --version | awk 'NR == 1'
else
  echo "clang: MISSING (not installed; no compiler substitution)"
fi

BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT
cd "$BUILD"

cat > answer.c <<'EOF'
int answer(void) { return 42; }
EOF

echo
echo "-- build commands --"
echo "riscv64-unknown-elf-gcc -march=rv64gc -mabi=lp64d -c answer.c -o rv64gc-lp64d.o"
riscv64-unknown-elf-gcc -march=rv64gc -mabi=lp64d -c answer.c -o rv64gc-lp64d.o
echo "riscv64-unknown-elf-gcc -march=rv64gc -mabi=lp64 -c answer.c -o rv64gc-lp64.o"
riscv64-unknown-elf-gcc -march=rv64gc -mabi=lp64 -c answer.c -o rv64gc-lp64.o
echo "riscv64-unknown-elf-gcc -march=rv64imac -mabi=lp64 -c answer.c -o rv64imac-lp64.o"
riscv64-unknown-elf-gcc -march=rv64imac -mabi=lp64 -c answer.c -o rv64imac-lp64.o
echo "riscv64-unknown-elf-gcc -nostdlib -Wl,-e,answer -o rv64gc-d-bare.elf rv64gc-lp64d.o"
riscv64-unknown-elf-gcc -nostdlib -Wl,-e,answer -o rv64gc-d-bare.elf rv64gc-lp64d.o

for name in rv64gc-lp64d.o rv64gc-lp64.o rv64imac-lp64.o rv64gc-d-bare.elf; do
  echo
  echo "===== SAMPLE $name ====="
  sha256sum "$name"
  echo "-- readelf -hW selected fields --"
  riscv64-unknown-elf-readelf -hW "$name" | grep -E 'Class:|Data:|Type:|Machine:|OS/ABI:|ABI Version:|Flags:'
  echo "-- readelf -nW --"
  riscv64-unknown-elf-readelf -nW "$name" 2>&1 || true
  if [[ "$name" == *.o ]]; then
    echo "-- readelf -A: RISC-V architecture attributes --"
    riscv64-unknown-elf-readelf -A "$name"
  fi
  echo "-- direct byte/section parse --"
  python3 /exp/inspect_elf.py "$name"
done

echo
echo "===== RISCV BYTE-CHECK SUMMARY ====="
python3 /exp/inspect_elf.py \
  rv64gc-lp64d.o rv64gc-lp64.o rv64imac-lp64.o rv64gc-d-bare.elf
echo "RISC-V objects and the bare-metal linked file were inspected statically; none was executed."
