#!/usr/bin/env python3
"""回归 runner：对照固定顺序与失败优先两种排序策略。

每个测试每轮恰好执行一次，排序只改变执行次序，不改变执行集合。
失败优先策略按历史失败的指数衰减权重降序排列，同权按测试 ID 兜底。
"""
import argparse
import json
import os
import time

from tests import (
    GAMMA,
    PRESEED_FAILS,
    STABLE_FAILS,
    duration,
    outcome,
    test_ids,
)


def build_history():
    """预灌历史：稳定失败测试带 3 条历史失败，其余测试历史为空。"""
    history = {tid: [] for tid in test_ids()}
    for tid in STABLE_FAILS:
        history[tid] = [True] * PRESEED_FAILS
    return history


def failure_score(history, tid, rnd):
    """rnd 轮开跑前的历史失败权重：指数衰减，越近的失败权重越高。"""
    events = history[tid]
    score = 0.0
    for age, failed in enumerate(reversed(events)):
        if failed:
            score += GAMMA ** age
    return score


def ordered_ids(strategy, history, rnd):
    ids = test_ids()
    if strategy == "fixed":
        return list(ids)
    scored = [(failure_score(history, tid, rnd), tid) for tid in ids]
    # 权重降序，同权按 ID 升序，保证排序确定性
    scored.sort(key=lambda item: (-item[0], item[1]))
    return [tid for _, tid in scored]


def run_round(strategy, history, rnd, out_lines):
    order = ordered_ids(strategy, history, rnd)
    scores_before = {
        tid: round(failure_score(history, tid, rnd), 4) for tid in test_ids()
    }
    round_start = time.monotonic()
    first_fail = None
    results = {}
    for index, tid in enumerate(order, start=1):
        t0 = time.monotonic()
        time.sleep(duration(tid))
        status = outcome(tid, rnd)
        wall_ms = round((time.monotonic() - round_start) * 1000, 1)
        test_ms = round((time.monotonic() - t0) * 1000, 1)
        results[tid] = status
        history[tid].append(status == "FAIL")
        mark = "FAIL" if status == "FAIL" else "pass"
        print(f"  r{rnd} #{index:02d} {tid} {mark} ({test_ms} ms, t={wall_ms} ms)")
        if status == "FAIL" and first_fail is None:
            first_fail = {
                "id": tid,
                "index": index,
                "wall_ms": wall_ms,
            }
    makespan_ms = round((time.monotonic() - round_start) * 1000, 1)
    record = {
        "round": rnd,
        "strategy": strategy,
        "order": order,
        "first_fail": first_fail,
        "makespan_ms": makespan_ms,
        "pass_set": sorted(tid for tid, st in results.items() if st == "PASS"),
        "fail_set": sorted(tid for tid, st in results.items() if st == "FAIL"),
        "scores_before": scores_before,
    }
    out_lines.append(record)
    ff = first_fail["id"] if first_fail else "-"
    fi = first_fail["index"] if first_fail else "-"
    fw = first_fail["wall_ms"] if first_fail else "-"
    print(
        f"  r{rnd} SUMMARY strategy={strategy} first_fail={ff} "
        f"position={fi} first_fail_ms={fw} makespan_ms={makespan_ms} "
        f"fails={len(record['fail_set'])}"
    )
    return record


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--strategy", choices=["fixed", "failed-first"], required=True)
    ap.add_argument("--rounds", type=int, default=8)
    ap.add_argument("--out", required=True)
    ap.add_argument("--label", required=True)
    args = ap.parse_args()

    os.makedirs(args.out, exist_ok=True)
    history = build_history()
    records = []
    print(f"== {args.label} strategy={args.strategy} rounds={args.rounds} ==")
    for rnd in range(1, args.rounds + 1):
        run_round(args.strategy, history, rnd, records)

    jsonl = os.path.join(args.out, f"{args.label}.jsonl")
    with open(jsonl, "w", encoding="utf-8") as fh:
        for rec in records:
            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")
    with open(os.path.join(args.out, f"{args.label}.order.tsv"), "w", encoding="utf-8") as fh:
        fh.write("round\tposition\ttest_id\tscore_before\n")
        for rec in records:
            for pos, tid in enumerate(rec["order"], start=1):
                fh.write(
                    f"{rec['round']}\t{pos}\t{tid}\t{rec['scores_before'][tid]}\n"
                )
    print(f"WROTE {jsonl}")


if __name__ == "__main__":
    main()
