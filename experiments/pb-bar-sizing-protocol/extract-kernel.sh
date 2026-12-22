#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
GUEST_IMAGE=${GUEST_IMAGE:-/opt/guest/noble-server-cloudimg-amd64.img}
OUTPUT_DIR=${OUTPUT_DIR:-"$ROOT/.extract"}
PYTHON_BIN=${PYTHON_BIN:-python3}

for tool in qemu-img debugfs dd "$PYTHON_BIN"; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Missing required tool: $tool" >&2
        exit 2
    }
done

WORK=$(mktemp -d "${TMPDIR:-/tmp}/pb066-extract.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

qemu-img convert -O raw "$GUEST_IMAGE" "$WORK/disk.raw"
read -r BOOT_START BOOT_SECTORS < <("$PYTHON_BIN" - "$WORK/disk.raw" <<'PY'
import struct
import sys
import uuid

with open(sys.argv[1], "rb") as disk:
    disk.seek(512)
    header = disk.read(512)
    if header[:8] != b"EFI PART":
        raise SystemExit("GPT header not found")
    entry_count = struct.unpack_from("<I", header, 80)[0]
    entry_size = struct.unpack_from("<I", header, 84)[0]
    entries_lba = struct.unpack_from("<Q", header, 72)[0]
    disk.seek(entries_lba * 512)
    wanted = uuid.UUID("bc13c2ff-59e6-4262-a352-b275fd6f7172")
    for _ in range(entry_count):
        entry = disk.read(entry_size)
        if uuid.UUID(bytes_le=entry[:16]) != wanted:
            continue
        first, last = struct.unpack_from("<QQ", entry, 32)
        print(first, last - first + 1)
        break
    else:
        raise SystemExit("Linux /boot partition not found")
PY
)

dd if="$WORK/disk.raw" of="$WORK/boot.ext4" bs=512 \
    skip="$BOOT_START" count="$BOOT_SECTORS" status=none
release=$(debugfs -R "ls -l /" "$WORK/boot.ext4" 2>/dev/null |
    awk '{print $NF}' | grep -E '^vmlinuz-[0-9]' | sort -V | tail -n 1 |
    sed 's/^vmlinuz-//')
if [ -z "$release" ]; then
    echo "No versioned kernel found in /boot" >&2
    exit 1
fi

mkdir -p "$OUTPUT_DIR"
debugfs -R "dump /vmlinuz-$release $OUTPUT_DIR/vmlinuz" \
    "$WORK/boot.ext4" >/dev/null 2>&1
debugfs -R "dump /initrd.img-$release $OUTPUT_DIR/initrd" \
    "$WORK/boot.ext4" >/dev/null 2>&1
test -s "$OUTPUT_DIR/vmlinuz"
test -s "$OUTPUT_DIR/initrd"
echo "Extracted kernel $release to $OUTPUT_DIR"
