#!/bin/bash
# Runs as root late in cloud-init and writes cold-boot state to serial port 2.
set +e
sleep 5
exec > /dev/ttyS1 2>&1

echo "PB065_GUEST_COLLECTION_BEGIN"
echo "===== guest environment ====="
date -u '+guest_time_utc=%Y-%m-%dT%H:%M:%SZ'
echo "collection_uptime_begin=$(cat /proc/uptime)"
uname -srm
if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "guest_os=${PRETTY_NAME}"
fi
lspci --version
echo "kernel_cmdline=$(cat /proc/cmdline)"

echo
echo "===== cold boot kernel log ====="
DMESG_FILE=/tmp/pb065-dmesg.txt
JOURNAL_FILE=/tmp/pb065-journal-kernel.txt
dmesg -b > "$DMESG_FILE" 2>&1
DMESG_RC=$?
if [ "$DMESG_RC" -eq 0 ] && head -n 8 "$DMESG_FILE" | grep -q 'Linux version'; then
    echo "kernel_log_source=dmesg --boot"
    echo "kernel_log_lines=$(wc -l < "$DMESG_FILE")"
    echo "kernel_log_first_line=$(head -n 1 "$DMESG_FILE")"
    echo "kernel_log_last_line=$(tail -n 1 "$DMESG_FILE")"
    echo "kernel_log_drop_markers=$(grep -c 'messages dropped\|printk:.*dropped' "$DMESG_FILE")"
    cat "$DMESG_FILE"
else
    echo "kernel_log_source=journalctl -k -b (dmesg_rc=$DMESG_RC)"
    journalctl -k -b -o short-monotonic --no-pager > "$JOURNAL_FILE" 2>&1
    echo "kernel_log_lines=$(wc -l < "$JOURNAL_FILE")"
    echo "kernel_log_first_line=$(head -n 1 "$JOURNAL_FILE")"
    echo "kernel_log_last_line=$(tail -n 1 "$JOURNAL_FILE")"
    cat "$JOURNAL_FILE"
fi

echo
echo "===== lspci -tv ====="
lspci -tv

echo
echo "===== lspci -D -nn ====="
lspci -D -nn

echo
echo "===== lspci -D -nnvv ====="
LSPCI_FULL=/tmp/pb065-lspci-full.txt
lspci -D -nnvv > "$LSPCI_FULL" 2>&1
cat "$LSPCI_FULL"

echo
echo "===== bridge bus and window summary ====="
awk '
/^[0-9a-f]+:[0-9a-f][0-9]:[0-9a-f]+\.[0-9]+ / {
    show = ($0 ~ /PCI bridge/)
    if (show) print ""
}
show && (/^[0-9a-f]+:/ || /Primary bus:/ || /Secondary bus:/ || /Subordinate bus:/ || /I\/O behind bridge:/ || /Memory behind bridge:/ || /Prefetchable memory behind bridge:/ || /Kernel driver in use:/) {
    print
}
' "$LSPCI_FULL"

echo
echo "===== capability summary from final config space ====="
awk '
/^[0-9a-f]+:[0-9a-f][0-9]:[0-9a-f]+\.[0-9]+ / { dev=$1 }
/Capabilities:/ { print dev " " $0 }
' "$LSPCI_FULL"

echo
echo "===== lspci -k ====="
lspci -k

echo
echo "===== sysfs PCI resource files in sorted BDF order ====="
for dev in /sys/bus/pci/devices/*; do
    [ -d "$dev" ] || continue
    echo "--- ${dev##*/} resource ---"
    cat "$dev/resource" 2>/dev/null
done

echo
echo "===== PCI device class and driver summary in sorted BDF order ====="
for dev in /sys/bus/pci/devices/*; do
    [ -d "$dev" ] || continue
    if [ -e "$dev/driver" ]; then
        driver=$(basename "$(readlink -f "$dev/driver")")
    else
        driver=none
    fi
    printf '%s class=%s vendor=%s device=%s driver=%s\n' \
        "${dev##*/}" \
        "$(cat "$dev/class" 2>/dev/null)" \
        "$(cat "$dev/vendor" 2>/dev/null)" \
        "$(cat "$dev/device" 2>/dev/null)" \
        "$driver"
done

echo
echo "===== /proc/iomem ====="
cat /proc/iomem

echo
echo "===== /proc/ioports ====="
cat /proc/ioports

echo
echo "===== NVMe device nodes and block size ====="
ls -l /dev/nvme* 2>/dev/null
for block in /sys/block/nvme*n*; do
    [ -d "$block" ] || continue
    printf '%s size_512b_sectors=%s\n' "${block##*/}" "$(cat "$block/size" 2>/dev/null)"
done

echo
echo "===== collection end context ====="
date -u '+guest_time_utc=%Y-%m-%dT%H:%M:%SZ'
echo "collection_uptime_end=$(cat /proc/uptime)"
echo "PB065_GUEST_COLLECTION_END"
sync
echo "PB065_COLLECTION_DONE" > /dev/ttyS0
# The system disk is disposable and collection has finished.
poweroff -f
