#!/usr/bin/env python3
"""Create a one-bit decoder mutant for the negative control."""

from pathlib import Path
import sys

source = Path(sys.argv[1])
destination = Path(sys.argv[2])
text = source.read_text(encoding="utf-8")
old = "bin_value[WIDTH-1] = gray[WIDTH-1];"
new = "bin_value[WIDTH-1] = ~gray[WIDTH-1];"
if text.count(old) != 1:
    raise SystemExit("expected exactly one top-bit assignment to mutate")
destination.write_text(text.replace(old, new), encoding="utf-8")
print("Mutated gray2bin top bit: bin[WIDTH-1] = ~gray[WIDTH-1]")
