#!/usr/bin/env python3
"""Read PCIe capabilities and AER registers without writing configuration space.

The output is line-oriented so the guest console log can be parsed later by
decode_aer.py.  Bit names and offsets follow Linux 6.8 UAPI pci_regs.h.
"""

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys

EXT_CAP_AER = 0x0001
PCI_CAP_EXPRESS = 0x10

PORT_TYPES = {
    0x0: "endpoint",
    0x1: "legacy-endpoint",
    0x4: "root-port",
    0x5: "switch-upstream-port",
    0x6: "switch-downstream-port",
    0x7: "pcie-to-pci-bridge",
    0x8: "pci-to-pcie-bridge",
    0x9: "rc-integrated-endpoint",
    0xA: "rc-event-collector",
}

# Evidence window: 18 dwords at AER-relative offsets 0x00-0x44 inclusive
# (72 bytes) per AER capability. This is not the total capability length, and
# listing an offset does not mean every optional field is implemented.
# Standard PCIe Root Control is at PCIe cap + 0x1c, not in this AER list.
REG_NAMES = {
    0x00: "EXT_HEADER",
    0x04: "UNCOR_STATUS",
    0x08: "UNCOR_MASK",
    0x0C: "UNCOR_SEVER",
    0x10: "COR_STATUS",
    0x14: "COR_MASK",
    0x18: "CAP_CONTROL",
    0x1C: "HEADER_LOG0",
    0x20: "HEADER_LOG1",
    0x24: "HEADER_LOG2",
    0x28: "HEADER_LOG3",
    0x2C: "ROOT_COMMAND",
    0x30: "ROOT_STATUS",
    0x34: "ERR_SRC_ID",
    0x38: "PREFIX_LOG0",
    0x3C: "PREFIX_LOG1",
    0x40: "PREFIX_LOG2",
    0x44: "PREFIX_LOG3",
}


def u16(data, offset):
    return int.from_bytes(data[offset:offset + 2], "little")


def u32(data, offset):
    return int.from_bytes(data[offset:offset + 4], "little")


def read_text(path):
    try:
        return path.read_text(errors="replace").strip()
    except OSError as exc:
        return f"ERROR:{type(exc).__name__}:{exc}"


def walk_standard_caps(cfg):
    caps = []
    if len(cfg) < 64 or not (u16(cfg, 0x06) & 0x0010):
        return caps
    offset = cfg[0x34] & 0xFC
    seen = set()
    while 0x40 <= offset <= 0xFC and offset not in seen:
        seen.add(offset)
        cap_id = cfg[offset]
        caps.append((cap_id, offset))
        offset = cfg[offset + 1] & 0xFC
    return caps


def walk_extended_caps(cfg):
    caps = []
    if len(cfg) < 0x104:
        return caps
    offset = 0x100
    seen = set()
    while 0x100 <= offset <= 0xFFC and offset not in seen:
        seen.add(offset)
        header = u32(cfg, offset)
        if header == 0 or header == 0xFFFFFFFF:
            break
        cap_id = header & 0xFFFF
        version = (header >> 16) & 0xF
        next_offset = (header >> 20) & 0xFFF
        caps.append((cap_id, version, offset, next_offset))
        if next_offset == 0:
            break
        offset = next_offset
    return caps


def setpci_read(bdf, offset):
    try:
        result = subprocess.run(
            ["setpci", "-s", bdf, f"{offset:03x}.l"],
            check=False, capture_output=True, text=True, timeout=5,
        )
    except (OSError, subprocess.SubprocessError) as exc:
        return f"ERROR:{type(exc).__name__}", 127
    value = result.stdout.strip().lower()
    if result.returncode != 0 or not value:
        detail = result.stderr.strip().replace("\n", " ")
        return f"ERROR:{detail or 'empty-output'}", result.returncode
    return value, result.returncode


def source_id(rid):
    return f"{rid >> 8:02x}:{(rid >> 3) & 0x1f:02x}.{rid & 7}"


def probe_device(device_dir, use_setpci):
    bdf = device_dir.name
    config_path = device_dir / "config"
    try:
        fd = os.open(config_path, os.O_RDONLY)
    except OSError as exc:
        print(f"PCI_ERROR bdf={bdf} open={type(exc).__name__}:{exc}")
        return

    try:
        try:
            cfg = os.pread(fd, 4096, 0)
        except OSError:
            cfg = os.pread(fd, 256, 0)
    finally:
        os.close(fd)

    if len(cfg) < 64:
        print(f"PCI_ERROR bdf={bdf} short_config_length={len(cfg)}")
        return

    command = u16(cfg, 0x04)
    status = u16(cfg, 0x06)
    vendor = u16(cfg, 0x00)
    device = u16(cfg, 0x02)
    revision = cfg[0x08]
    class_code = int.from_bytes(cfg[0x09:0x0C], "little")
    standard_caps = walk_standard_caps(cfg)
    extended_caps = walk_extended_caps(cfg)
    pcie_offsets = [off for cid, off in standard_caps if cid == PCI_CAP_EXPRESS]
    pcie_off = pcie_offsets[0] if pcie_offsets else None
    port_type = "not-pcie"
    devctl = None
    devsta = None
    if pcie_off is not None:
        pcie_caps = u16(cfg, pcie_off + 0x02)
        port_type_id = (pcie_caps >> 4) & 0xF
        port_type = PORT_TYPES.get(port_type_id, f"reserved-0x{port_type_id:x}")
        devctl = u16(cfg, pcie_off + 0x08)
        devsta = u16(cfg, pcie_off + 0x0A)

    aer_entries = [entry for entry in extended_caps if entry[0] == EXT_CAP_AER]
    aer = aer_entries[0][2] if aer_entries else None
    driver = "unbound"
    driver_link = device_dir / "driver"
    if driver_link.is_symlink():
        driver = os.path.basename(os.readlink(driver_link))
    print(
        f"PCI_FUNC bdf={bdf} vendor={vendor:04x} device={device:04x} "
        f"rev={revision:02x} class={class_code:06x} command=0x{command:04x} "
        f"status=0x{status:04x} driver={driver} pcie_cap="
        f"{'0x%02x' % pcie_off if pcie_off is not None else 'none'} "
        f"port={port_type} devctl={'0x%04x' % devctl if devctl is not None else 'none'} "
        f"devsta={'0x%04x' % devsta if devsta is not None else 'none'} "
        f"aer={'0x%03x' % aer if aer is not None else 'none'}"
    )
    print(
        f"CAP_LIST bdf={bdf} standard="
        + ",".join(f"{cid:02x}@{off:02x}" for cid, off in standard_caps)
        + " extended="
        + ",".join(f"{cid:04x}@{off:03x}/v{ver:x}" for cid, ver, off, _ in extended_caps)
    )

    aer_names = sorted(p.name for p in device_dir.glob("aer*"))
    print(f"AER_SYSFS_LIST bdf={bdf} names={','.join(aer_names) or 'none'}")
    for name in aer_names:
        path = device_dir / name
        if not path.is_file():
            continue
        content = read_text(path)
        for line in content.splitlines() or [""]:
            print(
                "AER_SYSFS_VALUE bdf=%s file=%s value=%s"
                % (bdf, name, json.dumps(line, ensure_ascii=True))
            )

    if aer is None:
        return

    aer_header = u32(cfg, aer)
    print(
        f"AER_DEVICE bdf={bdf} port={port_type} aer=0x{aer:03x} "
        f"aer_version={(aer_header >> 16) & 0xf} "
        f"next=0x{(aer_header >> 20) & 0xfff:03x} config_length={len(cfg)}"
    )
    for rel, name in REG_NAMES.items():
        offset = aer + rel
        if offset + 4 > len(cfg):
            print(
                f"AER_REG bdf={bdf} aer=0x{aer:03x} rel=0x{rel:02x} "
                f"name={name} value=UNREADABLE setpci=skipped match=no"
            )
            continue
        value = u32(cfg, offset)
        if use_setpci:
            setpci_value, rc = setpci_read(bdf, offset)
            if rc == 0:
                match = "yes" if int(setpci_value, 16) == value else "no"
            else:
                match = "setpci-error"
        else:
            setpci_value, match = "disabled", "disabled"
        print(
            f"AER_REG bdf={bdf} aer=0x{aer:03x} rel=0x{rel:02x} "
            f"name={name} value=0x{value:08x} "
            f"setpci={setpci_value} match={match}"
        )

    if aer + 0x38 + 4 <= len(cfg):
        source = u32(cfg, aer + 0x34)
        print(
            f"AER_SOURCE_DECODE bdf={bdf} correctable_id=0x{source & 0xffff:04x} "
            f"({source_id(source & 0xffff)}) uncorrectable_id=0x{(source >> 16) & 0xffff:04x} "
            f"({source_id((source >> 16) & 0xffff)})"
        )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--devices", default="/sys/bus/pci/devices")
    parser.add_argument("--no-setpci", action="store_true")
    args = parser.parse_args()

    root = Path(args.devices)
    if not root.is_dir():
        print(f"PCI_PROBE_ERROR missing device directory: {root}")
        return 2
    print("PCI_PROBE_BEGIN read_only=yes setpci=" + ("no" if args.no_setpci else "yes"))
    for device_dir in sorted(root.iterdir()):
        if device_dir.name.startswith("."):
            continue
        probe_device(device_dir, use_setpci=not args.no_setpci)
    print("PCI_PROBE_END")
    return 0


if __name__ == "__main__":
    sys.exit(main())
