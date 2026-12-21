#!/usr/bin/env python3
"""Generate deterministic uint32 datasets and distribution statistics."""

import argparse
import collections
import hashlib
import json
import math
import struct
from pathlib import Path

DISTRIBUTIONS = ("uniform", "sorted", "reverse", "duplicate", "skew")
UINT64_MASK = (1 << 64) - 1


class SplitMix64:
    def __init__(self, seed):
        self.state = seed & UINT64_MASK

    def next_u64(self):
        self.state = (self.state + 0x9E3779B97F4A7C15) & UINT64_MASK
        z = self.state
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & UINT64_MASK
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & UINT64_MASK
        return z ^ (z >> 31)

    def randbelow(self, limit):
        # Accept the largest range whose size is divisible by limit.
        threshold = (1 << 64) % limit
        while True:
            value = self.next_u64()
            if value >= threshold:
                return value % limit


def uniform_values(n, key_range, seed):
    rng = SplitMix64(seed)
    return [rng.randbelow(key_range) for _ in range(n)]


def hot_values(n, key_range, seed, hot_count, hot_n):
    rng = SplitMix64(seed)
    values = [rng.randbelow(hot_count) for _ in range(hot_n)]
    values.extend(rng.randbelow(key_range) for _ in range(n - hot_n))
    return values


def shuffled(values, seed):
    result = list(values)
    rng = SplitMix64(seed)
    for i in range(len(result) - 1, 0, -1):
        j = rng.randbelow(i + 1)
        result[i], result[j] = result[j], result[i]
    return result


def distribution_stats(values, key_range):
    n = len(values)
    counts = collections.Counter(values)
    ordered_counts = sorted(counts.values(), reverse=True)
    top10 = sum(ordered_counts[:10])
    entropy = 0.0
    for count in counts.values():
        p = count / n
        entropy -= p * math.log2(p)
    nondecreasing = sum(a <= b for a, b in zip(values, values[1:]))
    nonincreasing = sum(a >= b for a, b in zip(values, values[1:]))
    return {
        "n": n,
        "key_range": key_range,
        "distinct_keys": len(counts),
        "singleton_keys": sum(count == 1 for count in counts.values()),
        "max_frequency": ordered_counts[0],
        "top1_count": ordered_counts[0],
        "top1_share": ordered_counts[0] / n,
        "top10_count": top10,
        "top10_share": top10 / n,
        "entropy_bits": entropy,
        "nondecreasing_adjacent_share": nondecreasing / (n - 1),
        "nonincreasing_adjacent_share": nonincreasing / (n - 1),
    }


def write_u32(path, values):
    digest = hashlib.sha256()
    with path.open("wb") as f:
        for start in range(0, len(values), 16384):
            chunk = values[start:start + 16384]
            data = struct.pack("<%dI" % len(chunk), *chunk)
            f.write(data)
            digest.update(data)
    return digest.hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--n", type=int, default=1_000_000)
    parser.add_argument("--key-range", type=int, default=10_000_000)
    parser.add_argument("--queries", type=int, default=200_000)
    parser.add_argument("--seed", type=int, default=20261222)
    parser.add_argument("--query-seed", type=int, default=20261227)
    parser.add_argument("--output-dir", type=Path, default=Path("data"))
    args = parser.parse_args()
    if args.n < 2 or not (0 < args.key_range <= 2**32 - 1):
        parser.error("require n >= 2 and 0 < key_range <= 2^32-1")
    if not (0 < args.queries <= args.n):
        parser.error("queries must be in [1, n]")

    args.output_dir.mkdir(parents=True, exist_ok=True)
    base = uniform_values(args.n, args.key_range, args.seed)
    duplicate_seed = args.seed + 303
    duplicate_shuffle_seed = args.seed + 304
    skew_seed = args.seed + 403
    skew_shuffle_seed = args.seed + 404
    hot_n = args.n * 9 // 10
    datasets = {
        "uniform": base,
        "sorted": sorted(base),
        "reverse": sorted(base, reverse=True),
        "duplicate": shuffled(
            hot_values(args.n, args.key_range, duplicate_seed, 100, hot_n),
            duplicate_shuffle_seed,
        ),
        "skew": shuffled(
            hot_values(args.n, args.key_range, skew_seed, 10, hot_n),
            skew_shuffle_seed,
        ),
    }

    manifest = {
        "format": "little-endian uint32",
        "n": args.n,
        "key_range": args.key_range,
        "base_seed": args.seed,
        "uniform_algorithm": (
            f"SplitMix64 seed {args.seed}, unbiased rejection to "
            f"[0,{args.key_range}), n draws."
        ),
        "sorted_algorithm": "sorted(uniform), ascending, including duplicates",
        "reverse_algorithm": "sorted(uniform, reverse=True), including duplicates",
        "duplicate_algorithm": (
            f"First {hot_n} SplitMix64 draws from 0..99 and remaining "
            f"{args.n - hot_n} from 0..{args.key_range - 1}, seed "
            f"{duplicate_seed}; Fisher-Yates with seed {duplicate_shuffle_seed}."
        ),
        "skew_algorithm": (
            f"First {hot_n} SplitMix64 draws from 0..9 and remaining "
            f"{args.n - hot_n} from 0..{args.key_range - 1}, seed "
            f"{skew_seed}; Fisher-Yates with seed {skew_shuffle_seed}."
        ),
        "query_algorithm": (
            "Fisher-Yates shuffle of positions 0..n-1 with SplitMix64 seed "
            f"{args.query_seed}, then take the first {args.queries} positions."
        ),
        "distributions": {},
    }

    for name in DISTRIBUTIONS:
        values = datasets[name]
        sha256 = write_u32(args.output_dir / f"{name}.u32", values)
        stats = distribution_stats(values, args.key_range)
        stats["sha256"] = sha256
        manifest["distributions"][name] = stats
        print(
            f"DATA {name} distinct={stats['distinct_keys']} "
            f"top1={stats['top1_share']:.6f} top10={stats['top10_share']:.6f} "
            f"entropy={stats['entropy_bits']:.6f} sha256={sha256}"
        )

    positions = list(range(args.n))
    rng = SplitMix64(args.query_seed)
    for i in range(args.n - 1, 0, -1):
        j = rng.randbelow(i + 1)
        positions[i], positions[j] = positions[j], positions[i]
    query_positions = positions[:args.queries]
    query_hash = write_u32(args.output_dir / "query_positions.u32", query_positions)
    manifest["query_positions"] = {
        "count": args.queries,
        "sha256": query_hash,
        "meaning": "Original array positions; every lookup is a hit.",
    }
    with (args.output_dir / "manifest.json").open("w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print(f"DATA query_positions count={args.queries} sha256={query_hash}")


if __name__ == "__main__":
    main()
