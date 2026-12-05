#!/usr/bin/env python3
"""动态领取 runner：worker 从共享队列按完成顺序抢任务，没有固定分片清单。

每次运行的 worker-任务归属可能不同，但每个测试只被领取一次，
且单测结果只由 test_id 决定，因此跨运行、跨 runner 仍可原样复现。
"""
import argparse
import json
import os
import queue
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from common import run_one, test_ids  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--workers", type=int, required=True)
    ap.add_argument("--tests", type=int, default=48)
    ap.add_argument("--out", required=True)
    ap.add_argument("--label", required=True)
    args = ap.parse_args()

    root = os.path.abspath(args.out)
    assign_path = os.path.join(root, "assignments", f"{args.label}.tsv")
    result_dir = os.path.join(root, "results", args.label)
    os.makedirs(os.path.dirname(assign_path), exist_ok=True)
    os.makedirs(result_dir, exist_ok=True)

    work_q = queue.Queue()
    for tid in test_ids(args.tests):
        work_q.put(tid)

    lock = threading.Lock()
    assign_f = open(assign_path, "w", encoding="utf-8")
    assign_f.write("worker\ttest_id\treturncode\twall_s\tstart_epoch\n")
    failed = []
    counts = [0] * args.workers

    def worker(w):
        while True:
            try:
                tid = work_q.get_nowait()
            except queue.Empty:
                return
            t0 = time.time()
            _, rc, wall = run_one(tid, result_dir)
            with lock:
                counts[w] += 1
                assign_f.write(
                    f"{w}\t{tid}\t{rc}\t{wall:.4f}\t{t0:.3f}\n"
                )
                assign_f.flush()
                if rc != 0:
                    failed.append(tid)
            work_q.task_done()

    threads = [threading.Thread(target=worker, args=(w,))
               for w in range(args.workers)]
    t0 = time.time()
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    makespan = time.time() - t0
    assign_f.close()

    summary = {
        "mode": "dynamic-claim",
        "label": args.label,
        "workers": args.workers,
        "tests": args.tests,
        "failed": sorted(failed),
        "makespan_s": round(makespan, 4),
        "claims_per_worker": counts,
    }
    with open(os.path.join(root, "results", f"{args.label}.summary.json"), "w",
              encoding="utf-8") as f:
        json.dump(summary, f, ensure_ascii=False, indent=2)
    print(f"RUNNER {args.label} mode=dynamic-claim workers={args.workers} "
          f"makespan={makespan:.3f}s failed={sorted(failed)} "
          f"claims={counts}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
