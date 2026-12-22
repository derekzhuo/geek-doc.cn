#!/bin/bash
# Runs as root from the initrd hook and writes configuration-space evidence to ttyS1.
set +e
exec > /dev/ttyS1 2>&1

BDF_EDU=""
BDF_NVME=""
NVME_DRIVER=""

find_by_id() {
    local wanted=$1 dev vendor device
    for dev in /sys/bus/pci/devices/*; do
        [ -d "$dev" ] || continue
        vendor=$(cat "$dev/vendor" 2>/dev/null)
        device=$(cat "$dev/device" 2>/dev/null)
        if [ "$vendor:$device" = "$wanted" ]; then
            basename "$dev"
            return 0
        fi
    done
    return 1
}

print_device() {
    local bdf=$1 label=$2
    echo "===== device: $label $bdf ====="
    lspci -s "$bdf" -D -nnvvv
    echo "--- config first 64 bytes ---"
    lspci -s "$bdf" -xxx
    echo "--- sysfs resource ---"
    cat "/sys/bus/pci/devices/$bdf/resource"
    echo "--- driver ---"
    if [ -L "/sys/bus/pci/devices/$bdf/driver" ]; then
        readlink -f "/sys/bus/pci/devices/$bdf/driver"
    else
        echo "unbound"
    fi
}

mmio_check() {
    local stage=$1 bdf=$2
    python3 - "$stage" "$bdf" <<'PY'
import mmap
import os
import struct
import sys

stage, bdf = sys.argv[1], sys.argv[2]
path = f"/sys/bus/pci/devices/{bdf}/resource0"
try:
    fd = os.open(path, os.O_RDWR | os.O_SYNC)
    mapping = mmap.mmap(fd, 4096, flags=mmap.MAP_SHARED,
                        prot=mmap.PROT_READ | mmap.PROT_WRITE)
    ident = struct.unpack_from("<I", mapping, 0x00)[0]
    before = struct.unpack_from("<I", mapping, 0x04)[0]
    pattern = 0x12345678
    struct.pack_into("<I", mapping, 0x04, pattern)
    after = struct.unpack_from("<I", mapping, 0x04)[0]
    print(f"MMIO_{stage} bdf={bdf} id=0x{ident:08x} "
          f"liveness_before=0x{before:08x} written=0x{pattern:08x} "
          f"liveness_after=0x{after:08x} complement={'yes' if after == (pattern ^ 0xffffffff) else 'no'}")
    mapping.close()
    os.close(fd)
except Exception as exc:
    print(f"MMIO_{stage} bdf={bdf} error={type(exc).__name__}:{exc}")
PY
}

unbind_driver() {
    local bdf=$1 driver
    if [ ! -L "/sys/bus/pci/devices/$bdf/driver" ]; then
        echo "UNBIND bdf=$bdf driver=none"
        return 0
    fi
    driver=$(basename "$(readlink "/sys/bus/pci/devices/$bdf/driver")")
    if echo "$bdf" > "/sys/bus/pci/drivers/$driver/unbind" 2>/dev/null; then
        echo "UNBIND bdf=$bdf driver=$driver result=ok"
        sleep 1
        return 0
    fi
    echo "UNBIND bdf=$bdf driver=$driver result=failed"
    return 1
}

probe_bar() {
    local label=$1 bdf=$2 index=$3 width=$4
    local lo_reg="BASE_ADDRESS_$index" hi_reg="BASE_ADDRESS_$((index + 1))"
    local command_before command_disabled command_restored nodecode
    local original_lo original_hi readback_lo readback_hi restored_lo restored_hi
    local write_lo_rc=0 write_hi_rc=0 restore_lo_rc=0 restore_hi_rc=0
    local command_write_rc=0 command_restore_rc=0 restore_ok=no

    command_before=$(setpci -s "$bdf" COMMAND.w 2>/dev/null)
    original_lo=$(setpci -s "$bdf" "$lo_reg.l" 2>/dev/null)
    if [ "$width" = "64" ]; then
        original_hi=$(setpci -s "$bdf" "$hi_reg.l" 2>/dev/null)
    else
        original_hi="not-used"
    fi

    nodecode=$(printf '%04x' $((16#$command_before & ~16#0003)))
    setpci -s "$bdf" "COMMAND.w=$nodecode" 2>/dev/null
    command_write_rc=$?
    command_disabled=$(setpci -s "$bdf" COMMAND.w 2>/dev/null)

    setpci -s "$bdf" "$lo_reg.l=ffffffff" 2>/dev/null
    write_lo_rc=$?
    readback_lo=$(setpci -s "$bdf" "$lo_reg.l" 2>/dev/null)
    if [ "$width" = "64" ]; then
        setpci -s "$bdf" "$hi_reg.l=ffffffff" 2>/dev/null
        write_hi_rc=$?
        readback_hi=$(setpci -s "$bdf" "$hi_reg.l" 2>/dev/null)
    else
        readback_hi="not-used"
    fi

    if [ "$width" = "64" ]; then
        setpci -s "$bdf" "$hi_reg.l=$original_hi" 2>/dev/null
        restore_hi_rc=$?
    fi
    setpci -s "$bdf" "$lo_reg.l=$original_lo" 2>/dev/null
    restore_lo_rc=$?
    setpci -s "$bdf" "COMMAND.w=$command_before" 2>/dev/null
    command_restore_rc=$?
    command_restored=$(setpci -s "$bdf" COMMAND.w 2>/dev/null)
    restored_lo=$(setpci -s "$bdf" "$lo_reg.l" 2>/dev/null)
    if [ "$width" = "64" ]; then
        restored_hi=$(setpci -s "$bdf" "$hi_reg.l" 2>/dev/null)
    else
        restored_hi="not-used"
    fi

    if [ "$restored_lo" = "$original_lo" ] &&
       { [ "$width" != "64" ] || [ "$restored_hi" = "$original_hi" ]; } &&
       [ "$command_restored" = "$command_before" ]; then
        restore_ok=yes
    fi

    echo "PROBE_RESULT label=$label bdf=$bdf bar=$index width=$width"
    echo "PROBE_COMMAND bdf=$bdf before=0x$command_before nodecode=0x$nodecode disabled_readback=0x$command_disabled restored=0x$command_restored"
    echo "PROBE_ORIGINAL label=$label bdf=$bdf bar=$index lo=0x$original_lo hi=0x$original_hi"
    echo "PROBE_READBACK label=$label bdf=$bdf bar=$index lo=0x$readback_lo hi=0x$readback_hi"
    echo "PROBE_RESTORED label=$label bdf=$bdf bar=$index lo=0x$restored_lo hi=0x$restored_hi ok=$restore_ok"
    echo "PROBE_RC label=$label command_disable=$command_write_rc write_lo=$write_lo_rc write_hi=$write_hi_rc restore_lo=$restore_lo_rc restore_hi=$restore_hi_rc command_restore=$command_restore_rc"
}

echo "PB066_GUEST_COLLECTION_BEGIN"
date -u '+guest_time_utc=%Y-%m-%dT%H:%M:%SZ'
uname -srm
if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "guest_os=${PRETTY_NAME}"
fi
lspci --version
setpci --version 2>&1 | head -1
python3 --version

BDF_EDU=$(find_by_id '0x1234:0x11e8')
BDF_NVME=$(find_by_id '0x1b36:0x0010')
echo "TARGETS edu=$BDF_EDU nvme=$BDF_NVME"

echo
echo '$ lspci -D -nn'
lspci -D -nn
echo
echo '$ lspci -tv'
lspci -tv
echo
echo '$ cat /proc/iomem (before)'
cat /proc/iomem

if [ -n "$BDF_EDU" ]; then
    print_device "$BDF_EDU" edu
    mmio_check before "$BDF_EDU"
fi
if [ -n "$BDF_NVME" ]; then
    print_device "$BDF_NVME" nvme
    if [ -L "/sys/bus/pci/devices/$BDF_NVME/driver" ]; then
        NVME_DRIVER=$(basename "$(readlink "/sys/bus/pci/devices/$BDF_NVME/driver")")
    fi
fi

if [ -z "$BDF_EDU" ]; then
    echo "EDU_DEVICE_NOT_FOUND"
fi
if [ -z "$BDF_NVME" ]; then
    echo "NVME_DEVICE_NOT_FOUND"
fi

echo "PB066_TRACE_READY"
sleep 5

if [ -n "$BDF_EDU" ]; then
    unbind_driver "$BDF_EDU"
    probe_bar edu "$BDF_EDU" 0 32
    mmio_check after "$BDF_EDU"
fi

if [ -n "$BDF_NVME" ]; then
    if unbind_driver "$BDF_NVME"; then
        probe_bar nvme "$BDF_NVME" 0 64
    else
        echo "PROBE_SKIP label=nvme reason=driver_unbind_failed"
    fi
fi

echo "PB066_PROBE_DONE"
sleep 2

if [ -n "$BDF_EDU" ]; then
    echo "===== edu after restore ====="
    lspci -s "$BDF_EDU" -D -nnvvv
    lspci -s "$BDF_EDU" -xxx
    cat "/sys/bus/pci/devices/$BDF_EDU/resource"
fi
if [ -n "$BDF_NVME" ]; then
    echo "===== nvme after restore ====="
    lspci -s "$BDF_NVME" -D -nnvvv
    lspci -s "$BDF_NVME" -xxx
    cat "/sys/bus/pci/devices/$BDF_NVME/resource"
    if [ -n "$NVME_DRIVER" ]; then
        if echo "$BDF_NVME" > "/sys/bus/pci/drivers/$NVME_DRIVER/bind" 2>/dev/null; then
            sleep 2
            echo "NVME_REBIND bdf=$BDF_NVME driver=$NVME_DRIVER result=ok"
            lspci -s "$BDF_NVME" -k
        else
            echo "NVME_REBIND bdf=$BDF_NVME driver=$NVME_DRIVER result=failed"
        fi
    fi
fi

echo
echo '$ cat /proc/iomem (after)'
cat /proc/iomem
echo "PB066_GUEST_COLLECTION_END"
sync
echo "PB066_COLLECTION_DONE" > /dev/ttyS0
poweroff -f
