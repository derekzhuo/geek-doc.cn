#!/usr/bin/env python3
"""确定性假仿真器：同一份 test_id 在任何 worker、任何 runner 下产出同一结果。

随机源只由 test_id 决定，与进程号、worker 编号、分片方式完全无关，
这样才能验证「换 worker / 换分片策略不改变单测行为」。
失败集合固定，失败签名同样只由 test_id 决定，便于单进程原样复现。
"""
import argparse
import hashlib
import json
import os
import random
import sys
import time

STEPS = 2000
FAIL_IDS = (7, 23)
STRAGGLER_ID = 41
FNV_OFFSET = 0xCBF29CE484222325
FNV_PRIME = 0x100000001B3
MASK64 = 0xFFFFFFFFFFFFFFFF


def fnv_step(h, value):
    h ^= value & 0xFF
    return (h * FNV_PRIME) & MASK64


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--test-id", type=int, required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--fail-ids", default=",".join(str(i) for i in FAIL_IDS))
    args = ap.parse_args()

    fail_ids = {int(x) for x in args.fail_ids.split(",") if x}
    rng = random.Random(f"regtest:{args.test_id}")
    rng_tag = rng.randrange(1 << 32)

    checksum = FNV_OFFSET
    first_bad = None
    for step in range(STEPS):
        value = rng.randrange(1 << 32)
        checksum = fnv_step(checksum, value)
        checksum = fnv_step(checksum, value >> 8)
        if args.test_id in fail_ids and first_bad is None and step == STEPS // 2:
            first_bad = step

    sleep_s = 0.02 + (args.test_id % 5) * 0.02
    if args.test_id == STRAGGLER_ID:
        sleep_s = 0.6
    time.sleep(sleep_s)

    os.makedirs(args.out, exist_ok=True)
    result = {
        "test_id": args.test_id,
        "rng_tag": rng_tag,
        "checksum": f"0x{checksum:016x}",
        "steps": STEPS,
        "sleep_s": sleep_s,
        "pid": os.getpid(),
    }

    if first_bad is not None:
        signature = hashlib.sha256(
            f"fail:{args.test_id}:{first_bad}".encode()
        ).hexdigest()[:16]
        result["status"] = "fail"
        result["first_bad"] = first_bad
        result["signature"] = signature
        out_path = os.path.join(args.out, f"test-{args.test_id}.json")
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(result, f, ensure_ascii=False)
        print(
            f"SIM FAIL test={args.test_id} first_bad={first_bad} "
            f"signature={signature}",
            flush=True,
        )
        return 2

    result["status"] = "pass"
    out_path = os.path.join(args.out, f"test-{args.test_id}.json")
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(result, f, ensure_ascii=False)
    print(
        f"SIM PASS test={args.test_id} checksum={result['checksum']} "
        f"rng_tag={rng_tag}",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
