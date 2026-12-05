#!/usr/bin/env python3
"""把一次运行压缩成可提交的证据快照，避免几百个小 JSON 入库。"""
import argparse
import csv
import glob
import json
import os


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    args = ap.parse_args()
    root = args.root

    rows = []
    for label in ("hash-run-1", "hash-run-2", "hash-run-3",
                  "claim-run-1", "claim-run-2", "claim-run-3"):
        summary_path = os.path.join(root, "results", f"{label}.summary.json")
        with open(summary_path, encoding="utf-8") as f:
            s = json.load(f)
        rows.append({
            "label": label,
            "mode": s["mode"],
            "makespan_s": s["makespan_s"],
            "failed": ",".join(str(x) for x in s["failed"]),
            "partition_or_claims": json.dumps(
                s.get("partition_sizes", s.get("claims_per_worker")),
                ensure_ascii=False),
        })
    with open(os.path.join(root, "run-summary.tsv"), "w",
              encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]), delimiter="\t")
        w.writeheader()
        w.writerows(rows)

    checksums = {}
    for path in sorted(glob.glob(os.path.join(root, "results", "hash-run-1",
                                              "test-*.json"))):
        with open(path, encoding="utf-8") as f:
            r = json.load(f)
        checksums[r["test_id"]] = {
            "status": r["status"],
            "checksum": r["checksum"],
            "rng_tag": r["rng_tag"],
        }
    with open(os.path.join(root, "checksums.json"), "w",
              encoding="utf-8") as f:
        json.dump(checksums, f, ensure_ascii=False, indent=2, sort_keys=True)

    print(f"snapshot written: {root}/run-summary.tsv, checksums.json")


if __name__ == "__main__":
    main()
