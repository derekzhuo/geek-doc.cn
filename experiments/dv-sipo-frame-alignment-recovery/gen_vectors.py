#!/usr/bin/env python3
"""Generate deterministic interface vectors; payload bits are LSB first."""

import sys
from pathlib import Path


def bits_lsb(value):
    return [(value >> index) & 1 for index in range(8)]


def main():
    output = Path(sys.argv[1] if len(sys.argv) > 1 else "logs/vectors.txt")
    rows = []
    manifest = []

    def add(rst_n, valid, start, data, label):
        cycle = len(rows)
        rows.append((cycle, rst_n, valid, start, data))
        manifest.append(f"VECTOR cycle={cycle:02d} rst_n={rst_n} valid={valid} "
                        f"start={start} data={data} scenario={label}")

    def frame(value, label, bubbles_after=()):
        for index, bit in enumerate(bits_lsb(value)):
            add(1, 1, int(index == 0), bit, label)
            if index in bubbles_after:
                add(1, 0, 0, 0, f"{label}_bubble")
                add(1, 0, 0, 1, f"{label}_bubble")

    add(0, 0, 0, 0, "initial_reset")
    add(0, 1, 1, 1, "reset_ignores_start")
    frame(0xA6, "normal_a6")
    add(1, 0, 0, 0, "idle")
    frame(0x3C, "bubble_3c", bubbles_after=(2,))
    for bit in (1, 0, 1):
        add(1, 1, 0, bit, "orphan_bits_rejected")
    frame(0xB5, "recover_b5")
    for bit in bits_lsb(0x7E):
        add(1, 1, 0, bit, "missing_start_7e_rejected")
    for index, bit in enumerate(bits_lsb(0x11)[:4]):
        add(1, 1, int(index == 0), bit, "partial_11_before_reset")
    add(0, 1, 0, 1, "reset_discards_partial")
    add(0, 1, 1, 0, "reset_discards_partial")
    frame(0x5A, "post_reset_5a")
    for index, bit in enumerate(bits_lsb(0xF0)[:4]):
        add(1, 1, int(index == 0), bit, "aborted_f0")
    frame(0x69, "restart_69")
    add(1, 0, 0, 0, "final_idle")

    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text("".join(f"{c} {r} {v} {s} {d:x}\n" for c, r, v, s, d in rows),
                      encoding="ascii")
    output.with_name("vectors-manifest.log").write_text("\n".join(manifest) + "\n",
                                                       encoding="ascii")
    print(f"GENERATED cycles={len(rows)} vectors={output}")


if __name__ == "__main__":
    main()
