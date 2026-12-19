#!/usr/bin/env python3
"""Decode PCIe LnkCap/LnkSta and MPS from an lspci -xxx serial capture.

The input must contain both device header lines and raw 256-byte config-space
hex dump lines. No sysfs or host PCI access is performed.
"""

import argparse
import csv
import re
import struct
import sys

BDF_RE = re.compile(
    r"^([0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7])\s+(.*)$"
)
HEX_RE = re.compile(r"^([0-9a-fA-F]{2,3}):((?:\s+[0-9a-fA-F]{2}){16})\s*$")
SPEEDS = {
    0: "unknown",
    1: "2.5",
    2: "5",
    3: "8",
    4: "16",
    5: "32",
    6: "64",
}
MPS = {0: 128, 1: 256, 2: 512, 3: 1024, 4: 2048, 5: 4096}


def u16(data, offset):
    return struct.unpack_from("<H", data, offset)[0]


def u32(data, offset):
    return struct.unpack_from("<I", data, offset)[0]


def decode(log_text):
    devices = {}
    order = []
    current = None

    for raw_line in log_text.splitlines():
        line = raw_line.rstrip("\r")
        match = BDF_RE.match(line)
        if match:
            current = match.group(1).lower()
            if current not in devices:
                devices[current] = {
                    "device": match.group(2).strip(),
                    "data": bytearray(256),
                    "have_hex": False,
                }
                order.append(current)
            elif not devices[current]["device"]:
                devices[current]["device"] = match.group(2).strip()
            continue

        match = HEX_RE.match(line)
        if match and current:
            offset = int(match.group(1), 16)
            values = bytes(int(value, 16) for value in match.group(2).split())
            if offset + len(values) <= 256:
                devices[current]["data"][offset : offset + len(values)] = values
                devices[current]["have_hex"] = True

    rows = []
    for bdf in order:
        dev = devices[bdf]
        data = dev["data"]
        if not dev["have_hex"] or not (u16(data, 0x06) & 0x0010):
            continue

        cap_offset = data[0x34] & 0xFC
        express_offset = None
        seen = set()
        while cap_offset and cap_offset not in seen and cap_offset + 2 <= 256:
            seen.add(cap_offset)
            cap_id = data[cap_offset]
            next_offset = data[cap_offset + 1] & 0xFC
            if cap_id == 0x10:
                express_offset = cap_offset
                break
            if next_offset == cap_offset:
                break
            cap_offset = next_offset

        if express_offset is None or express_offset + 0x14 > 256:
            continue

        lnkcap = u32(data, express_offset + 0x0C)
        lnksta = u16(data, express_offset + 0x12)
        devcap = u32(data, express_offset + 0x04)
        devctl = u16(data, express_offset + 0x08)
        max_speed_code = lnkcap & 0x0F
        current_speed_code = lnksta & 0x0F
        rows.append(
            {
                "bdf": bdf,
                "device": dev["device"],
                "express_cap_offset": f"0x{express_offset:02x}",
                "lnkcap_raw": f"0x{lnkcap:08x}",
                "max_speed_gt_s": SPEEDS.get(max_speed_code, f"code_{max_speed_code}"),
                "max_width": f"x{(lnkcap >> 4) & 0x3F}",
                "lnksta_raw": f"0x{lnksta:04x}",
                "current_speed_gt_s": SPEEDS.get(
                    current_speed_code, f"code_{current_speed_code}"
                ),
                "current_width": f"x{(lnksta >> 4) & 0x3F}",
                "link_training": int(bool(lnksta & 0x0800)),
                "dll_active": int(bool(lnksta & 0x2000)),
                "devcap_mps_bytes": MPS.get(devcap & 0x07, "reserved"),
                "devctl_mps_bytes": MPS.get((devctl >> 5) & 0x07, "reserved"),
            }
        )
    return rows


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("log", help="combined guest log containing lspci -xxx")
    parser.add_argument("--csv", help="write decoded rows to this CSV file")
    args = parser.parse_args()

    with open(args.log, "r", encoding="utf-8", errors="replace") as handle:
        rows = decode(handle.read())

    fields = [
        "bdf",
        "express_cap_offset",
        "lnkcap_raw",
        "max_speed_gt_s",
        "max_width",
        "lnksta_raw",
        "current_speed_gt_s",
        "current_width",
        "link_training",
        "dll_active",
        "devcap_mps_bytes",
        "devctl_mps_bytes",
        "device",
    ]
    if args.csv:
        with open(args.csv, "w", encoding="utf-8", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=fields)
            writer.writeheader()
            writer.writerows(rows)

    print("BDF         cap   LnkCap      max        LnkSta   current     LT/DLLA MPS")
    for row in rows:
        max_link = f"{row['max_speed_gt_s']}GT/s {row['max_width']}"
        current_link = f"{row['current_speed_gt_s']}GT/s {row['current_width']}"
        print(
            f"{row['bdf']}  {row['express_cap_offset']}  "
            f"{row['lnkcap_raw']}  {max_link:<12}"
            f"{row['lnksta_raw']}  {current_link:<11}"
            f"{row['link_training']}/{row['dll_active']}     "
            f"{row['devcap_mps_bytes']}/{row['devctl_mps_bytes']}"
        )
    print(f"express_functions={len(rows)}")
    return 0 if rows else 1


if __name__ == "__main__":
    sys.exit(main())
