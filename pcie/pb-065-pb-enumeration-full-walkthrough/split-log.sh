#!/usr/bin/env bash
# Split the second-serial collection log into reviewable raw evidence files.
set -euo pipefail

LOG=${1:?usage: split-log.sh GUEST_LOG OUTPUT_DIR}
OUT=${2:?usage: split-log.sh GUEST_LOG OUTPUT_DIR}
mkdir -p "$OUT"

awk -v out="$OUT" '
{ sub(/\r$/, "") }
/^===== .* =====$/ {
    section=$0
    sub(/^===== /, "", section)
    sub(/ =====$/, "", section)
    if (section == "guest environment") file="guest-environment.txt"
    else if (section == "cold boot kernel log") file="kernel-log.txt"
    else if (section == "lspci -tv") file="lspci-tree.txt"
    else if (section == "lspci -D -nn") file="lspci-bdf.txt"
    else if (section == "lspci -D -nnvv") file="lspci-full.txt"
    else if (section == "bridge bus and window summary") file="bridges.txt"
    else if (section == "capability summary from final config space") file="capabilities.txt"
    else if (section == "lspci -k") file="drivers-lspci.txt"
    else if (section == "sysfs PCI resource files in sorted BDF order") file="sysfs-resource.txt"
    else if (section == "PCI device class and driver summary in sorted BDF order") file="drivers-sysfs.txt"
    else if (section == "/proc/iomem") file="iomem.txt"
    else if (section == "/proc/ioports") file="ioports.txt"
    else if (section == "NVMe device nodes and block size") file="nvme.txt"
    else if (section == "collection end context") file="collection-end.txt"
    else file=""
    next
}
file != "" { print > (out "/" file) }
' "$LOG"

# The dmesg records start with a bracket timestamp. If journalctl is used as
# fallback, preserve that complete kernel-log.txt instead of mixing formats.
grep -E '^\[[[:space:]]*[0-9]+\.[0-9]+\]' "$OUT/kernel-log.txt" > "$OUT/dmesg-raw.txt" || true
if [ -s "$OUT/dmesg-raw.txt" ]; then
    nl -ba "$OUT/dmesg-raw.txt" | grep -Ei 'pci|nvme|edu|xhci|ahci' > "$OUT/pci-dmesg-events.numbered.txt" || true
else
    nl -ba "$OUT/kernel-log.txt" | grep -Ei 'pci|nvme|edu|xhci|ahci' > "$OUT/pci-dmesg-events.numbered.txt" || true
fi

wc -l "$LOG" "$OUT"/dmesg-raw.txt "$OUT"/lspci-full.txt \
    > "$OUT/evidence-line-counts.txt"
