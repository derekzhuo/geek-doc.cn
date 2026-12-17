#!/usr/bin/env python3
"""Generate independent binary/Gray expected vectors in $readmemh format."""

import json
import random
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VECTOR_DIR = ROOT / "vectors"
RESULT_DIR = ROOT / "results"


def binary_to_gray(width: int, binary: int) -> int:
    gray = 0
    for i in range(width):
        higher = (binary >> (i + 1)) & 1 if i + 1 < width else 0
        current = (binary >> i) & 1
        gray |= (higher ^ current) << i
    return gray


def gray_to_binary(width: int, gray: int) -> int:
    binary = 0
    for i in range(width):
        # b[i] = XOR of g[width-1:i], evaluated without the RTL recurrence.
        prefix = gray >> i
        parity = prefix.bit_count() & 1
        binary |= parity << i
    return binary


def make_vectors(width: int, count: int) -> list[tuple[int, int]]:
    mask = (1 << width) - 1
    if count == 1 << width:
        inputs = range(count)
    elif width == 16 and count == 64:
        directed = [0, 1, 2, 0x5555, 0xAAAA, mask - 1, mask]
        rng = random.Random(20261218)
        inputs = directed + rng.sample(range(1 << width), count - len(directed))
    else:
        raise ValueError(f"unsupported vector schedule: WIDTH={width}, count={count}")

    vectors = []
    for binary in inputs:
        gray = binary_to_gray(width, binary)
        assert gray_to_binary(width, gray) == binary
        assert gray <= mask and binary <= mask
        vectors.append((binary, gray))
    assert len(vectors) == count
    return vectors


def main() -> None:
    VECTOR_DIR.mkdir(exist_ok=True)
    RESULT_DIR.mkdir(exist_ok=True)

    schedule = [(width, 1 << width) for width in range(1, 9)]
    schedule.append((16, 64))
    manifest = {"exhaustive_widths": list(range(1, 9)), "random_seed": 20261218,
                "exhaustive_inputs": 0, "supplemental_inputs": 0, "files": []}

    for width, count in schedule:
        vectors = make_vectors(width, count)
        path = VECTOR_DIR / f"w{width}.memh"
        digits = (2 * width + 3) // 4
        lines = [f"{(binary << width) | gray:0{digits}x}" for binary, gray in vectors]
        path.write_text("\n".join(lines) + "\n", encoding="ascii")

        entry = {"width": width, "count": count, "file": f"vectors/w{width}.memh"}
        manifest["files"].append(entry)
        if width <= 8:
            manifest["exhaustive_inputs"] += count
        else:
            manifest["supplemental_inputs"] += count

    assert manifest["exhaustive_inputs"] == 510
    (RESULT_DIR / "vector-manifest.json").write_text(
        json.dumps(manifest, indent=2) + "\n", encoding="utf-8"
    )
    print(f"Generated 510 exhaustive inputs for WIDTH=1..8 and 64 WIDTH=16 vectors")


if __name__ == "__main__":
    main()
