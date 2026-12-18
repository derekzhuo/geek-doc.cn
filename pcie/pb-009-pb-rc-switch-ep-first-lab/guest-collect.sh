#!/bin/bash
# Runs as root during cloud-init and writes topology evidence to serial port 2.
set +e
exec > /dev/ttyS1 2>&1

echo "PB009_GUEST_COLLECTION_BEGIN"
date -u '+guest_time_utc=%Y-%m-%dT%H:%M:%SZ'
uname -srm
if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "guest_os=${PRETTY_NAME}"
fi
lspci --version

echo
echo "===== lspci -tv ====="
lspci -tv

echo
echo "===== lspci -D -nn ====="
lspci -D -nn

echo
echo "===== lspci -D -nnvv ====="
lspci -D -nnvv

echo
echo "===== lspci -k ====="
lspci -k

echo
echo "===== PCI device class and driver summary ====="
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
echo "===== NVMe device nodes and block size ====="
ls -l /dev/nvme* 2>/dev/null
for block in /sys/block/nvme*n*; do
    [ -d "$block" ] || continue
    printf '%s size_512b_sectors=%s\n' "${block##*/}" "$(cat "$block/size" 2>/dev/null)"
done

echo "PB009_GUEST_COLLECTION_END"
sync
echo "PB009_COLLECTION_DONE" > /dev/ttyS0
# The system disk is disposable and collection has finished.
poweroff -f
