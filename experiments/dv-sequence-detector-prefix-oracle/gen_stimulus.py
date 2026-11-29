#!/usr/bin/env python3
"""Create directed boundaries followed by a fixed-seed random bit stream."""

import random
import sys
from pathlib import Path


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: python3 gen_stimulus.py <output>")

    directed = [
        (0, 1), (0, 1),
        (1, 0),
        (1, 1), (1, 1), (1, 0), (1, 1),
        (1, 1), (1, 0), (1, 1),
        (0, 1), (0, 0),
        (1, 0), (1, 1), (1, 1), (1, 0), (1, 1),
    ]
    rng = random.Random(1101)
    stream = list(directed)
    for step in range(len(directed), 97):
        rst_n = 0 if step in {34, 35, 67} else 1
        stream.append((rst_n, rng.randrange(2)))

    output = Path(sys.argv[1])
    output.write_text("".join(f"{rst_n} {bit}\n" for rst_n, bit in stream), encoding="ascii")
    reset_steps = [step for step, (rst_n, _) in enumerate(stream) if rst_n == 0]
    print(
        f"STIMULUS seed=1101 steps={len(stream)} directed={len(directed)} "
        f"random={len(stream) - len(directed)} reset_steps={','.join(map(str, reset_steps))}"
    )


if __name__ == "__main__":
    main()
