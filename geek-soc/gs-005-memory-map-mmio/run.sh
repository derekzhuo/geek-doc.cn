#!/usr/bin/env bash
# GS-005 memory-map assertions: red (pre-patch) / green (post-patch) runner.
#
#   QEMU=/path/to/qemu-system-riscv64 bash run.sh red    # expect GS005_MAP_FAIL
#   QEMU=/path/to/qemu-system-riscv64 bash run.sh green  # expect GS005_MAP_PASS
#
# green mode also replays the GS-004 exit-code test to prove the re-wired
# finisher did not break the bare-metal exit contract (needs firmware.bin).
set -u
MODE=${1:?usage: bash run.sh red|green}
QEMU=${QEMU:?set QEMU=/path/to/qemu-system-riscv64}
HERE=$(cd "$(dirname "$0")" && pwd)

case "$MODE" in
  red)
    python3 "$HERE/qtest_memmap.py" --qemu "$QEMU" --expect-window
    echo "GS005 red run finished (exit $?)";;
  green)
    python3 "$HERE/qtest_memmap.py" --qemu "$QEMU" --expect-window || exit 1
    FW=${FIRMWARE:-$HERE/../gs-004-bare-metal-first-exit/build/firmware.bin}
    if [ -f "$FW" ]; then
      python3 "$HERE/../gs-004-bare-metal-first-exit/qtest_exit.py" \
        --qemu "$QEMU" --firmware "$FW" || exit 1
    else
      echo "GS005 regression skipped: firmware.bin not found at $FW"
    fi;;
  *)
    echo "usage: bash run.sh red|green" >&2; exit 2;;
esac
