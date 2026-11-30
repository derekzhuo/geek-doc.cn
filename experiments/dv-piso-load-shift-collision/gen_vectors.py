#!/usr/bin/env python3
"""Generate deterministic PISO interface vectors; no DUT state is read."""
from pathlib import Path

OUT = Path(__file__).resolve().parent / "logs" / "vectors.txt"
rows = []
cycle = 0

def emit(label, rst_n=1, load=0, shift=0, data=0):
    global cycle
    cycle += 1
    rows.append((cycle, label, rst_n, load, shift, data))

def frame(label, data, tail_idle=0, extra_shifts=0):
    emit(f"{label}_load", load=1, data=data)
    for index in range(1, 8):
        emit(f"{label}_b{index}", shift=1, data=data ^ 0xFF)
    for index in range(tail_idle):
        emit(f"{label}_hold{index}", data=0x5A)
    for index in range(extra_shifts):
        emit(f"{label}_extra{index}", shift=1, data=0xC3)

# Reset, all four control combinations while empty, and empty shift attempts.
emit("reset_assert", rst_n=0, load=1, shift=1, data=0xA6)
emit("reset_release", rst_n=1)
for load, shift in ((0, 0), (0, 1), (1, 0), (1, 1)):
    emit(f"empty_l{load}s{shift}", load=load, shift=shift, data=0x96)
    if load:
        emit(f"empty_l{load}s{shift}_stop", rst_n=0)
        emit(f"empty_l{load}s{shift}_release")

# Exhaust all four load/shift combinations at every active bit index.
# Each subcase starts from a fresh 0xD3 frame, advances to the selected index,
# applies the control pair, then resets so subcases cannot contaminate each other.
for index in range(8):
    for load, shift in ((0, 0), (0, 1), (1, 0), (1, 1)):
        tag = f"matrix_i{index}_l{load}s{shift}"
        emit(f"{tag}_load", load=1, data=0xD3)
        for step in range(index):
            emit(f"{tag}_advance{step}", shift=1, data=0x2C)
        emit(tag, load=load, shift=shift, data=0x69)
        emit(f"{tag}_reset", rst_n=0, load=load, shift=shift, data=0xFF)
        emit(f"{tag}_release")

# Same-packet collision followed by ordinary shifts: load must win, not consume bit 1.
emit("collision_load", load=1, shift=1, data=0xA6)
emit("collision_hold")
for index in range(1, 8):
    emit(f"collision_b{index}", shift=1)
emit("collision_last_hold")
emit("collision_extra0", shift=1)
emit("collision_extra1", shift=1)

# Last-bit persistence across idle, then two post-last shifts.
frame("last_window", 0x81, tail_idle=2, extra_shifts=2)

# Back-to-back replacement proves load is accepted even while valid is high.
frame("replace_old", 0xF0, tail_idle=0, extra_shifts=0)
# Replace before the old frame finishes, then send the complete new frame.
emit("replace_restart", load=1, data=0x3C)
for index in range(1, 8):
    emit(f"replace_new_b{index}", shift=1)
emit("replace_new_extra", shift=1)

# A final reset and empty shifts check that stale last-bit data cannot restart output.
emit("final_reset", rst_n=0, shift=1, data=0xFF)
emit("final_release")
for index in range(4):
    emit(f"final_empty_shift{index}", shift=1, data=0xFF)

OUT.parent.mkdir(parents=True, exist_ok=True)
with OUT.open("w", encoding="ascii") as handle:
    for row in rows:
        cycle, label, rst_n, load, shift, data = row
        handle.write(f"{cycle} {label} {rst_n} {load} {shift} {data:02x}\n")
print(f"VECTORS cycles={cycle} matrix_cases=32 path=logs/vectors.txt")
