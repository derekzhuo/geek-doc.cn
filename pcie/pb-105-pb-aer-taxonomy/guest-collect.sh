#!/bin/bash
# Read-only AER capability and baseline evidence collector.
set +e
exec > /dev/ttyS1 2>&1

echo "PB105_GUEST_COLLECTION_BEGIN"
date -u '+guest_time_utc=%Y-%m-%dT%H:%M:%SZ'
uname -srm
if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "guest_os=${PRETTY_NAME}"
fi
lspci --version
setpci --version 2>&1 | head -n 1
python3 --version
echo "kernel_cmdline=$(cat /proc/cmdline)"
echo "read_only_notice=no configuration-space writes; no error injection"

echo
echo '$. /boot/config CONFIG_PCIEAER / CONFIG_PCIEPORTBUS'
for config in "/boot/config-$(uname -r)" /boot/config; do
    if [ -r "$config" ]; then
        echo "kernel_config=$config"
        grep -E '^CONFIG_(PCIEAER|PCIEPORTBUS|PCIEPORTBUS_AER|PCI_ERROR_RECOVERY)=' "$config"
    fi
done

echo
echo '$ lspci -D -nn'
lspci -D -nn
echo
echo '$ lspci -tv'
lspci -tv
echo
echo '$ lspci -D -nnvvv'
lspci -D -nnvvv

echo
echo '$ /proc/interrupts filtered for PCIe/AER/PME'
grep -Ei 'aer|pcie|pme' /proc/interrupts

echo
echo '$ dmesg (complete current kernel ring buffer)'
dmesg --nopager
echo "DMESG_EXIT=$?"

echo
echo '$ python3 /tmp/pb105-aer-probe.py'
python3 /tmp/pb105-aer-probe.py
PROBE_RC=$?
echo "AER_PROBE_RC=$PROBE_RC"

echo "PB105_GUEST_COLLECTION_END"
sync
echo "PB105_COLLECTION_DONE" > /dev/ttyS0
poweroff -f
