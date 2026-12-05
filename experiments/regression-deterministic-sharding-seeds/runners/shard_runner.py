#!/usr/bin/env python3
"""稳定 hash 分片 runner：分片清单只由测试 ID 与 worker 数决定。

每个 worker 拿到固定清单后独立串行执行，重复运行的分片结果逐字节一致。
"""
import argparse
import json
import os
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import run_one, stable_bucket, test_ids  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--workers", type=int, required=True)
    ap.add_argument("--tests", type=int, default=48)
    ap.add_argument("--out", required=True)
    ap.add_argument("--label", required=True)
    args = ap.parse_args()

    root = os.path.abspath(args.out)
    manifest_dir = os.path.join(root, "manifests", args.label)
    assign_path = os.path.join(root, "assignments", f"{args.label}.tsv")
    result_dir = os.path.join(root, "results", args.label)
    os.makedirs(manifest_dir, exist_ok=True)
    os.makedirs(os.path.dirname(assign_path), exist_ok=True)
    os.makedirs(result_dir, exist_ok=True)

    ids = test_ids(args.tests)
    partitions = [[] for _ in range(args.workers)]
    for tid in ids:
        partitions[stable_bucket(tid, args.workers)].append(tid)

    for w, part in enumerate(partitions):
        with open(os.path.join(manifest_dir, f"worker-{w}.txt"), "w",
                  encoding="utf-8") as f:
            f.write("\n".join(str(t) for t in part) + "\n")

    lock = threading.Lock()
    assign_f = open(assign_path, "w", encoding="utf-8")
    assign_f.write("worker\ttest_id\treturncode\twall_s\tstart_epoch\n")
    failed = []

    def worker(w, part):
        nonlocal failed
        for tid in part:
            t0 = time.time()
            _, rc, wall = run_one(tid, result_dir)
            with lock:
                assign_f.write(
                    f"{w}\t{tid}\t{rc}\t{wall:.4f}\t{t0:.3f}\n"
                )
                assign_f.flush()
                if rc != 0:
                    failed.append(tid)

    threads = [
        threading.Thread(target=worker, args=(w, part))
        for w, part in enumerate(partitions)
    ]
    t0 = time.time()
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    makespan = time.time() - t0
    assign_f.close()

    summary = {
        "mode": "stable-hash",
        "label": args.label,
        "workers": args.workers,
        "tests": args.tests,
        "failed": sorted(failed),
        "makespan_s": round(makespan, 4),
        "partition_sizes": [len(p) for p in partitions],
    }
    with open(os.path.join(root, "results", f"{args.label}.summary.json"), "w",
              encoding="utf-8") as f:
        json.dump(summary, f, ensure_ascii=False, indent=2)
    print(f"RUNNER {args.label} mode=stable-hash workers={args.workers} "
          f"makespan={makespan:.3f}s failed={sorted(failed)}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
