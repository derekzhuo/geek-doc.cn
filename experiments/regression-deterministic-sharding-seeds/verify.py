#!/usr/bin/env python3
"""核验四条不变量：完整覆盖、分片确定、跨模式结果一致、失败可单进程复现。"""
import argparse
import glob
import json
import os
import sys


def load_assign(path):
    rows = []
    with open(path, encoding="utf-8") as f:
        header = f.readline()
        assert header.startswith("worker"), f"bad header: {path}"
        for line in f:
            worker, tid, rc, wall, epoch = line.rstrip("\n").split("\t")
            rows.append((int(worker), int(tid), int(rc), float(wall)))
    return rows


def check_coverage(label, rows, n):
    ids = [r[1] for r in rows]
    missing = sorted(set(range(n)) - set(ids))
    dupes = sorted(t for t in set(ids) if ids.count(t) > 1)
    status = "OK" if not missing and not dupes else "FAIL"
    print(f"[coverage] {label}: {status} n={len(ids)} "
          f"missing={missing} dupes={dupes}")
    return not missing and not dupes


def read_manifest(path):
    with open(path, encoding="utf-8") as f:
        return [int(x) for x in f.read().split()]


def check_manifest_stable(root, labels, workers):
    ref = None
    ok = True
    for label in labels:
        mdir = os.path.join(root, "manifests", label)
        current = []
        for w in range(workers):
            current.append(read_manifest(os.path.join(mdir, f"worker-{w}.txt")))
        if ref is None:
            ref = current
            print(f"[manifest] {labels[0]} baseline saved, "
                  f"sizes={[len(p) for p in current]}")
        elif current != ref:
            ok = False
            print(f"[manifest] {label}: FAIL differs from baseline")
    if ok:
        print(f"[manifest] {','.join(labels)}: OK identical across runs")
    return ok


def check_claim_varies(root, labels):
    assignments = []
    for label in labels:
        rows = load_assign(os.path.join(root, "assignments", f"{label}.tsv"))
        assignments.append({tid: w for w, tid, _, _ in rows})
    diffs = []
    for i in range(1, len(assignments)):
        changed = sum(
            1 for tid in assignments[0]
            if assignments[0][tid] != assignments[i][tid]
        )
        diffs.append(changed)
    ok = all(d > 0 for d in diffs)
    print(f"[claim] worker assignment changed test counts vs first run: "
          f"{diffs} -> {'OK varies' if ok else 'FAIL identical'}")
    return ok


def load_results(root, label, n):
    out = {}
    for path in glob.glob(os.path.join(root, "results", label, "test-*.json")):
        with open(path, encoding="utf-8") as f:
            r = json.load(f)
        out[r["test_id"]] = r
    assert len(out) == n, f"{label}: only {len(out)}/{n} result files"
    return out


def check_cross_mode(root, hash_label, claim_label, n):
    h = load_results(root, hash_label, n)
    c = load_results(root, claim_label, n)
    mismatches = []
    for tid in range(n):
        for key in ("checksum", "rng_tag", "status", "steps"):
            if h[tid][key] != c[tid][key]:
                mismatches.append((tid, key, h[tid][key], c[tid][key]))
    ok = not mismatches
    print(f"[cross-mode] {hash_label} vs {claim_label}: "
          f"{'OK all 48 tests identical' if ok else 'FAIL ' + str(mismatches[:3])}")
    return ok


def check_reproduce(root, hash_label, fail_ids, standalone_dir):
    parallel = load_results(root, hash_label, 48)
    ok = True
    for tid in fail_ids:
        sp = os.path.join(standalone_dir, f"test-{tid}.json")
        with open(sp, encoding="utf-8") as f:
            single = json.load(f)
        same = (
            single["signature"] == parallel[tid]["signature"]
            and single["first_bad"] == parallel[tid]["first_bad"]
            and single["checksum"] == parallel[tid]["checksum"]
            and single["status"] == "fail"
        )
        print(f"[reproduce] test {tid}: "
              f"{'OK' if same else 'FAIL'} signature={single['signature']} "
              f"first_bad={single['first_bad']}")
        ok = ok and same
    return ok


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--tests", type=int, default=48)
    ap.add_argument("--fail-ids", default="7,23")
    ap.add_argument("--standalone-dir", required=True)
    args = ap.parse_args()

    hash_labels = ["hash-run-1", "hash-run-2", "hash-run-3"]
    claim_labels = ["claim-run-1", "claim-run-2", "claim-run-3"]
    fail_ids = [int(x) for x in args.fail_ids.split(",")]

    results = []
    for label in hash_labels + claim_labels:
        rows = load_assign(os.path.join(args.root, "assignments",
                                        f"{label}.tsv"))
        results.append(check_coverage(label, rows, args.tests))
    results.append(check_manifest_stable(args.root, hash_labels, args.workers))
    results.append(check_claim_varies(args.root, claim_labels))
    results.append(check_cross_mode(args.root, "hash-run-1", "claim-run-1",
                                    args.tests))
    results.append(check_reproduce(args.root, "hash-run-1", fail_ids,
                                   args.standalone_dir))

    if all(results):
        print("VERIFY ALL-OK")
        return 0
    print("VERIFY FAILED")
    return 1


if __name__ == "__main__":
    sys.exit(main())
