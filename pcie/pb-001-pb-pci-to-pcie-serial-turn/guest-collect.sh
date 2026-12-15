#!/bin/bash
# Runs as root during cloud-init; send only topology information to serial port 2.
set +e
exec > /dev/ttyS1 2>&1

echo "PB001_GUEST_COLLECTION_BEGIN"
date -u '+guest_time_utc=%Y-%m-%dT%H:%M:%SZ'
uname -srm
if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "guest_os=${PRETTY_NAME}"
fi
lspci --version

echo
echo "===== lspci -D -nn ====="
lspci -D -nn

echo
echo "===== lspci -tv ====="
lspci -tv

echo
echo "===== lspci -D -nnvv ====="
lspci -D -nnvv

echo
echo "===== PCI bus sysfs summary ====="
for dev in /sys/bus/pci/devices/*; do
    [ -d "$dev" ] || continue
    printf '%s class=%s vendor=%s device=%s\n' \
        "${dev##*/}" \
        "$(cat "$dev/class" 2>/dev/null)" \
        "$(cat "$dev/vendor" 2>/dev/null)" \
        "$(cat "$dev/device" 2>/dev/null)"
done

echo "PB001_GUEST_COLLECTION_END"
sync
echo "PB001_COLLECTION_DONE" > /dev/ttyS0
# The overlay is disposable and sync has completed; skip slow userspace shutdown.
poweroff -f
