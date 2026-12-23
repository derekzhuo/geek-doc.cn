#!/bin/bash
# Runs as root during cloud-init. Output goes to the second serial port.
# Every PCI configuration access in this script is a read; no configuration
# register is written. Only the CF8 address latch (0xCF8) is written with
# target addresses, which is how configuration reads are selected.
set +e
exec > /dev/ttyS1 2>&1

echo "PB004_GUEST_COLLECTION_BEGIN"
date -u '+guest_time_utc=%Y-%m-%dT%H:%M:%SZ'
uname -srm
if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "guest_os=${PRETTY_NAME}"
fi
lspci --version

echo
echo "===== PCI topology ====="
lspci -D -nn
lspci -tv

echo
echo "===== kernel configuration access mode ====="
dmesg 2>/dev/null | grep -E 'PCI: Using configuration' | head -n 5
grep -E '0cf8' /proc/ioports || true
if [ -r /sys/firmware/acpi/tables/MCFG ]; then
    echo "PB004_ACPI_MCFG present=yes"
else
    echo "PB004_ACPI_MCFG present=no"
fi

echo
echo "===== traced reads: setpci and direct CF8/CFC ====="
echo "PB004_TRACE_REQUEST"
# Allow the host to enable the QEMU pci_cfg_read trace event.
sleep 6

read_setpci() {
    local bdf="$1"
    local reg="$2"
    local val
    val=$(setpci -s "$bdf" "$reg" 2>/dev/null)
    echo "PB004_GUEST tool=setpci bdf=$bdf reg=$reg value=0x$val"
}

read_setpci 0000:00:02.0 00.l
read_setpci 0000:01:02.0 00.l
read_setpci 0000:02:01.0 00.l
read_setpci 0000:00:03.0 18.l
read_setpci 0000:01:01.0 18.l

echo "PB004_SECTION direct_cf8_probe_begin"
base64 -d > /tmp/cf8_probe <<'B64'
__CF8_PROBE_B64__
B64
chmod 0755 /tmp/cf8_probe
/tmp/cf8_probe
echo "PB004_SECTION direct_cf8_probe_end rc=$?"

echo "PB004_TRACE_END"
# Give the host time to disable tracing before the guest powers off.
sleep 5

echo "PB004_GUEST_COLLECTION_END"
sync
echo "PB004_COLLECTION_DONE" > /dev/ttyS0
poweroff -f
