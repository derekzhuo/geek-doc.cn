#!/bin/bash
# Runs as root during cloud-init and writes PCIe link evidence to serial port 2.
set +e
exec > /dev/ttyS1 2>&1

echo "PB015_GUEST_COLLECTION_BEGIN"
date -u '+guest_time_utc=%Y-%m-%dT%H:%M:%SZ'
uname -srm
if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "guest_os=${PRETTY_NAME}"
fi
lspci --version

echo
echo '$ lspci -D -nn'
lspci -D -nn

echo
echo '$ lspci -tv'
lspci -tv

echo
echo '$ lspci -D -nnvv'
lspci -D -nnvv

echo
echo '$ lspci -D -nnxxx'
lspci -D -nnxxx

echo
echo '===== sysfs link and payload values ====='
for dev in /sys/bus/pci/devices/*; do
    [ -d "$dev" ] || continue
    printf '%s' "${dev##*/}"
    for attr in current_link_speed current_link_width max_link_speed max_link_width; do
        if [ -r "$dev/$attr" ]; then
            printf ' %s=%s' "$attr" "$(cat "$dev/$attr" 2>/dev/null)"
        fi
    done
    printf '\n'
done

echo "PB015_GUEST_COLLECTION_END"
sync
echo "PB015_COLLECTION_DONE" > /dev/ttyS0
poweroff -f
