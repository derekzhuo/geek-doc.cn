#!/usr/bin/env python3
import random
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "vectors" / "pipe_alu_basic.vec"


def calculate(op, a, b):
    if op == 0:
        return (a + b) & 0xFFFF
    if op == 1:
        return (a - b) & 0xFFFF
    if op == 2:
        return a ^ b
    return (a * b) & 0xFFFF


def main():
    rng = random.Random(20261213)
    rows = []
    valid_1 = data_1 = valid_2 = data_2 = out_valid = out_data = 0

    for cycle in range(4096):
        if cycle < 2:
            rst, in_valid, op, a, b = 1, 0, 0, 0, 0
        elif cycle < 22:
            rst = 0
            in_valid = 1 if cycle % 3 != 0 else 0
            op = (cycle - 2) % 4
            a = [0, 1, 15, 255, 128][(cycle - 2) % 5]
            b = [0, 2, 1, 255, 127][(cycle - 2) % 5]
        else:
            rst = 0
            in_valid = rng.randrange(2)
            op = rng.randrange(4)
            a = rng.randrange(256)
            b = rng.randrange(256)

        if rst:
            valid_1 = data_1 = valid_2 = data_2 = out_valid = out_data = 0
        else:
            next_valid_1 = in_valid
            next_data_1 = calculate(op, a, b)
            next_valid_2 = valid_1
            next_data_2 = data_1
            next_out_valid = valid_2
            next_out_data = data_2
            valid_1, data_1 = next_valid_1, next_data_1
            valid_2, data_2 = next_valid_2, next_data_2
            out_valid, out_data = next_out_valid, next_out_data

        rows.append(
            f"{rst} {in_valid} {op:x} {a:02x} {b:02x} "
            f"{out_valid} {out_data:04x}"
        )

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("\n".join(rows) + "\n", encoding="ascii")
    print(f"wrote {len(rows)} vectors to {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
