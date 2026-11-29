#!/usr/bin/env python3
"""Independent frame assembler using only rst_n/valid/start/data inputs."""

import sys
from pathlib import Path


def main():
    source = Path(sys.argv[1])
    output = Path(sys.argv[2])
    receiving = False
    count = 0
    value = 0
    accepted = []
    resets = 0
    valid_cycles = 0

    for line in source.read_text(encoding="ascii").splitlines():
        cycle_text, rst_text, valid_text, start_text, data_text = line.split()
        cycle = int(cycle_text)
        rst_n, valid, start = int(rst_text), int(valid_text), int(start_text)
        data = int(data_text, 16) & 1
        if not rst_n:
            receiving = False
            count = 0
            value = 0
            resets += 1
            continue
        if not valid:
            continue
        valid_cycles += 1
        if start:
            receiving = True
            count = 1
            value = data
        elif receiving:
            value |= data << count
            count += 1
            if count == 8:
                accepted.append((cycle, value))
                receiving = False
                count = 0
                value = 0

    lines = [f"EXPECT,{cycle},{byte:02x}" for cycle, byte in accepted]
    # Three deliberately incomplete/misaligned sequences must not complete.
    lines.append(f"REF_SUMMARY cycles={cycle + 1} valid={valid_cycles} resets={resets} "
                 f"accepted={len(accepted)} intended_rejected=3")
    output.write_text("\n".join(lines) + "\n", encoding="ascii")
    print(lines[-1])


if __name__ == "__main__":
    main()
