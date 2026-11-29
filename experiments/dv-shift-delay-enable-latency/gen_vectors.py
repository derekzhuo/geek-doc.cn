#!/usr/bin/env python3
"""Generate the deterministic interface-only stimulus used by the testbench."""

CONTROLS = {
    1: (0, 0, 0),
    2: (1, 1, 0), 3: (1, 1, 0),
    4: (1, 0, 0), 5: (1, 0, 0),
    6: (1, 1, 0), 7: (1, 1, 0), 8: (1, 0, 0),
    9: (0, 0, 0),
    10: (1, 1, 0), 11: (1, 1, 0),
    12: (1, 1, 1),
    13: (1, 1, 0), 14: (1, 1, 0), 15: (1, 0, 0),
    16: (1, 1, 0), 17: (1, 1, 0),
    18: (1, 1, 1),
    19: (1, 0, 0),
    20: (1, 1, 0), 21: (1, 1, 0), 22: (1, 1, 0),
    23: (1, 1, 0), 24: (1, 1, 0),
    25: (0, 0, 0),
    26: (1, 0, 0), 27: (1, 1, 0), 28: (1, 1, 0),
    29: (1, 0, 0), 30: (1, 0, 0), 31: (1, 0, 0),
    32: (1, 1, 0), 33: (1, 1, 0), 34: (1, 1, 0),
    35: (1, 1, 1), 36: (1, 1, 1),
    37: (1, 1, 0), 38: (1, 0, 0), 39: (1, 1, 0),
    40: (1, 1, 0), 41: (1, 1, 0), 42: (1, 1, 0),
    43: (1, 0, 0), 44: (1, 1, 0),
}


def main():
    with open("vectors.txt", "w", encoding="ascii") as stream:
        stream.write("# cycle rst_n en bypass seq birth\n")
        for cycle in range(1, 45):
            rst_n, en, bypass = CONTROLS[cycle]
            seq = 1000 + cycle
            stream.write(f"{cycle} {rst_n} {en} {bypass} {seq} {cycle}\n")


if __name__ == "__main__":
    main()
