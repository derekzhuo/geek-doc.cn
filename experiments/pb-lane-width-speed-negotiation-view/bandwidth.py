#!/usr/bin/env python3
"""Recalculate PCIe line-coded capacity and a narrowly scoped MWr TLP example.

GB means 10^9 bytes. The TLP ratio excludes physical-layer framing, ACK/FC
DLLPs, ordered sets, gaps, replay, host software and workload-level metadata.
It is not a measured application throughput.
"""

import argparse
import csv

GENERATIONS = [
    # name, transfers/s per lane, encoding efficiency
    ("1.0", 2.5e9, 8.0 / 10.0),
    ("2.0", 5.0e9, 8.0 / 10.0),
    ("3.0", 8.0e9, 128.0 / 130.0),
    ("4.0", 16.0e9, 128.0 / 130.0),
    ("5.0", 32.0e9, 128.0 / 130.0),
]
WIDTHS = (1, 4, 8, 16)


def line_rows():
    rows = []
    for generation, transfers, encoding in GENERATIONS:
        per_lane = transfers * encoding / 8.0 / 1e9
        row = {
            "generation": generation,
            "gt_s": f"{transfers / 1e9:g}",
            "encoding": "8b/10b" if generation in ("1.0", "2.0") else "128b/130b",
            "encoding_efficiency": f"{encoding:.9f}",
            "per_lane_gb_s": f"{per_lane:.9f}",
        }
        for width in WIDTHS:
            row[f"x{width}_gb_s"] = f"{per_lane * width:.6f}"
        rows.append(row)
    return rows


def tlp_rows():
    rows = []
    # 64-bit Memory Write: 4-DW header; optional ECRC is explicitly toggled.
    # Data link layer adds a 2-byte sequence number and 4-byte LCRC.
    for payload in (64, 128, 256, 512):
        for ecrc in (0, 4):
            header = 16
            sequence = 2
            lcrc = 4
            total = payload + header + ecrc + sequence + lcrc
            efficiency = payload / total
            gen3_x4_code = 8e9 * (128 / 130) / 8 * 4 / 1e9
            rows.append(
                {
                    "transaction": "MWr_64bit_address",
                    "payload_bytes": payload,
                    "header_bytes": header,
                    "ecrc_bytes": ecrc,
                    "sequence_bytes": sequence,
                    "lcrc_bytes": lcrc,
                    "tlp_and_link_bytes": total,
                    "payload_ratio": f"{efficiency:.9f}",
                    "gen3_x4_this_tlp_ceiling_gb_s": f"{gen3_x4_code * efficiency:.6f}",
                }
            )
    return rows


def write_csv(path, rows):
    with open(path, "w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--line-csv", help="write generation/width capacity CSV")
    parser.add_argument("--tlp-csv", help="write MWr overhead CSV")
    args = parser.parse_args()

    lines = line_rows()
    print("单向、扣除线路编码后的容量上限（GB/s，10^9 B/s）")
    print("Gen  GT/s  encoding   per-lane   x1      x4      x8      x16")
    for row in lines:
        print(
            f"{row['generation']:>3}  {row['gt_s']:>4}  {row['encoding']:<9} "
            f"{float(row['per_lane_gb_s']):.6f}  "
            + "  ".join(f"{float(row[f'x{w}_gb_s']):7.3f}" for w in WIDTHS)
        )
    if args.line_csv:
        write_csv(args.line_csv, lines)

    tlps = tlp_rows()
    print("\n64 位地址 MWr 的单一包结构账（不含物理帧、其他 DLLP、软件开销）")
    print("payload ECRC total ratio   Gen3 x4 payload ceiling")
    for row in tlps:
        print(
            f"{row['payload_bytes']:>7}  {row['ecrc_bytes']:>4} "
            f"{row['tlp_and_link_bytes']:>5} "
            f"{float(row['payload_ratio']) * 100:6.2f}%  "
            f"{row['gen3_x4_this_tlp_ceiling_gb_s']} GB/s"
        )
    if args.tlp_csv:
        write_csv(args.tlp_csv, tlps)


if __name__ == "__main__":
    main()
