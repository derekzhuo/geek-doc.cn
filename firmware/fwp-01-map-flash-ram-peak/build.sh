#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

CC="${CC:-arm-none-eabi-gcc}"
AR="${AR:-arm-none-eabi-ar}"
SIZE="${SIZE:-arm-none-eabi-size}"
NM="${NM:-arm-none-eabi-nm}"
OBJDUMP="${OBJDUMP:-arm-none-eabi-objdump}"

CFLAGS=(
  -mcpu=cortex-m3
  -mthumb
  -std=c11
  -Wall
  -Wextra
  -Werror
  -ffunction-sections
  -fdata-sections
  -fno-common
  -fno-builtin
  -I"$ROOT/src"
  -I"$ROOT/support"
)

rm -rf "$ROOT/build" "$ROOT/results"
mkdir -p "$ROOT/results"

build_variant() {
  local name="$1"
  local opt="$2"
  local extra="$3"
  local dir="$ROOT/build/$name"
  mkdir -p "$dir"

  echo "===== build $name: $opt CONFIG_EXTRA_LUT=$extra ====="
  "$CC" "${CFLAGS[@]}" "$opt" -DCONFIG_EXTRA_LUT="$extra" -DBUILD_LABEL="\"$name\"" \
    -c "$ROOT/src/main.c" -o "$dir/main.o"
  "$CC" "${CFLAGS[@]}" "$opt" -DCONFIG_EXTRA_LUT="$extra" \
    -c "$ROOT/src/metrics.c" -o "$dir/metrics.o"
  "$CC" "${CFLAGS[@]}" "$opt" -DCONFIG_EXTRA_LUT="$extra" \
    -c "$ROOT/src/diagnostics.c" -o "$dir/diagnostics.o"
  "$CC" "${CFLAGS[@]}" "$opt" \
    -c "$ROOT/src/protocol.c" -o "$dir/protocol.o"
  "$CC" "${CFLAGS[@]}" "$opt" \
    -c "$ROOT/src/board_uart.c" -o "$dir/board_uart.o"
  "$CC" "${CFLAGS[@]}" "$opt" \
    -c "$ROOT/support/checksum.c" -o "$dir/checksum.o"
  "$CC" "${CFLAGS[@]}" "$opt" \
    -c "$ROOT/support/font.c" -o "$dir/font.o"
  "$CC" -mcpu=cortex-m3 -mthumb -x assembler-with-cpp \
    -c "$ROOT/src/startup.S" -o "$dir/startup.o"

  (
    cd "$dir"
    "$AR" rcs libsupport.a checksum.o font.o
    "$CC" -mcpu=cortex-m3 -mthumb -nostdlib \
      -Wl,--gc-sections -Wl,--print-memory-usage \
      -Wl,-Map=firmware.map -T "$ROOT/linker.ld" \
      -o firmware.elf \
      startup.o main.o metrics.o diagnostics.o protocol.o board_uart.o \
      libsupport.a 2>&1 | tee "$ROOT/results/$name.link.log"
    "$SIZE" firmware.elf | tee "$ROOT/results/$name.size.txt"
    "$SIZE" -A firmware.elf > "$ROOT/results/$name.size-A.txt"
    "$NM" -S --size-sort firmware.elf > "$ROOT/results/$name.nm-size.txt"
    "$OBJDUMP" -h firmware.elf > "$ROOT/results/$name.section-headers.txt"
    cp firmware.map "$ROOT/results/$name.map"
  )
  python3 "$ROOT/analyze_map.py" "$ROOT/results/$name.map" \
    --size-file "$ROOT/results/$name.size.txt" --top 12 \
    --json-out "$ROOT/results/$name.analysis.json" \
    > "$ROOT/results/$name.analysis.txt"
  python3 "$ROOT/analyze_map.py" "$ROOT/results/$name.map" \
    --size-file "$ROOT/results/$name.size.txt" --top 12 --group symbol \
    > "$ROOT/results/$name.symbols.txt"
}

build_variant size -Os 0
build_variant o0 -O0 0
build_variant fat -Os 1

python3 "$ROOT/analyze_map.py" --selftest > "$ROOT/results/parser-selftest.txt"
python3 "$ROOT/analyze_map.py" "$ROOT/results/size.map" \
  --diff "$ROOT/results/o0.map" --top 10 > "$ROOT/results/diff-size-o0.txt"
python3 "$ROOT/analyze_map.py" "$ROOT/results/size.map" \
  --diff "$ROOT/results/fat.map" --top 10 > "$ROOT/results/diff-size-fat.txt"

"$CC" --version | head -n 1 | tee "$ROOT/results/toolchain.txt"
"$SIZE" --version | head -n 1 >> "$ROOT/results/toolchain.txt"
qemu-system-arm --version | head -n 1 >> "$ROOT/results/toolchain.txt"
python3 --version >> "$ROOT/results/toolchain.txt"
