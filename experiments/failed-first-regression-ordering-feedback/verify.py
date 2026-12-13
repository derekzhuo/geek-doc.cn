#!/usr/bin/env python3
"""不变量核验与跨 sweep 汇总。

检查项：
1. 每轮每个策略的执行序列都是 24 个测试的排列（不漏不重）；
2. 两种策略同轮的 PASS/FAIL 集合逐轮一致（排序不改最终结果）；
3. 8 轮累计每个测试恰好执行 8 次（无饿死）；
4. 汇总 5 个 sweep 的首个失败墙钟/序号与 makespan 中位数，产出绘图 TSV；
5. 导出失败优先策略下 flaky 测试 T07 的逐轮权重轨迹。
"""
import argparse
import glob
import json
import os
import statistics

from tests import FLAKY, N_TESTS, test_ids


def load_sweep(sweep_dir):
    data = {}
    for strategy in ("fixed", "failed-first"):
        path = os.path.join(sweep_dir, f"{strategy}.jsonl")
        with open(path, encoding="utf-8") as fh:
            data[strategy] = [json.loads(line) for line in fh if line.strip()]
    return data


def median(values):
    return round(statistics.median(values), 1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    ap.add_argument("--rounds", type=int, default=8)
    ap.add_argument("--sweeps", type=int, default=5)
    args = ap.parse_args()

    sweep_dirs = sorted(glob.glob(os.path.join(args.root, "sweep-*")))
    assert len(sweep_dirs) == args.sweeps, f"expect {args.sweeps} sweeps, got {len(sweep_dirs)}"
    all_runs = [load_sweep(d) for d in sweep_dirs]
    failures = []

    # 不变量 1/2：排列 + 集合一致
    for si, run in enumerate(all_runs, start=1):
        for rnd in range(args.rounds):
            for strategy in ("fixed", "failed-first"):
                rec = run[strategy][rnd]
                if sorted(rec["order"]) != test_ids():
                    failures.append(f"sweep{si} r{rnd+1} {strategy} order not permutation")
                if len(rec["order"]) != N_TESTS:
                    failures.append(f"sweep{si} r{rnd+1} {strategy} order size {len(rec['order'])}")
            a, b = run["fixed"][rnd], run["failed-first"][rnd]
            if a["pass_set"] != b["pass_set"] or a["fail_set"] != b["fail_set"]:
                failures.append(f"sweep{si} r{rnd+1} result sets diverge")

    # 不变量 3：8 轮每测试执行次数 == 8
    counts = {strategy: {tid: 0 for tid in test_ids()}
              for strategy in ("fixed", "failed-first")}
    for run in all_runs:
        for strategy in ("fixed", "failed-first"):
            for rec in run[strategy]:
                for tid in rec["order"]:
                    counts[strategy][tid] += 1
    for strategy in ("fixed", "failed-first"):
        for tid, n in counts[strategy].items():
            if n != args.rounds * args.sweeps:
                failures.append(f"{strategy} {tid} executed {n} times")

    summary_dir = os.path.join(args.root, "summary")
    os.makedirs(summary_dir, exist_ok=True)

    # 汇总中位数 TSV（供 matplotlib）
    with open(os.path.join(summary_dir, "medians.tsv"), "w", encoding="utf-8") as fh:
        fh.write("round\tfixed_first_fail_ms\tff_first_fail_ms\t"
                 "fixed_first_fail_pos\tff_first_fail_pos\t"
                 "fixed_makespan_ms\tff_makespan_ms\n")
        for rnd in range(args.rounds):
            f_wall = [run["fixed"][rnd]["first_fail"]["wall_ms"] for run in all_runs]
            p_wall = [run["failed-first"][rnd]["first_fail"]["wall_ms"] for run in all_runs]
            f_pos = [run["fixed"][rnd]["first_fail"]["index"] for run in all_runs]
            p_pos = [run["failed-first"][rnd]["first_fail"]["index"] for run in all_runs]
            f_mk = [run["fixed"][rnd]["makespan_ms"] for run in all_runs]
            p_mk = [run["failed-first"][rnd]["makespan_ms"] for run in all_runs]
            fh.write(
                f"{rnd+1}\t{median(f_wall)}\t{median(p_wall)}\t"
                f"{median(f_pos)}\t{median(p_pos)}\t"
                f"{median(f_mk)}\t{median(p_mk)}\n"
            )

    # 执行计数
    with open(os.path.join(summary_dir, "execution-counts.tsv"), "w", encoding="utf-8") as fh:
        fh.write("test_id\tfixed_count\tfailed_first_count\n")
        for tid in test_ids():
            fh.write(f"{tid}\t{counts['fixed'][tid]}\t{counts['failed-first'][tid]}\n")

    # flaky 权重轨迹（取 sweep-1 的失败优先运行）
    with open(os.path.join(summary_dir, "flaky-scores.tsv"), "w", encoding="utf-8") as fh:
        fh.write("round\ttest_id\tscore_before\tposition\tstatus\n")
        ff_run = all_runs[0]["failed-first"]
        for rec in ff_run:
            rnd = rec["round"]
            for tid in FLAKY:
                pos = rec["order"].index(tid) + 1
                status = "FAIL" if tid in rec["fail_set"] else "PASS"
                fh.write(
                    f"{rnd}\t{tid}\t{rec['scores_before'][tid]}\t{pos}\t{status}\n"
                )

    # 新增失败的反馈滞后观察（sweep-1）
    with open(os.path.join(summary_dir, "new-fail-lag.tsv"), "w", encoding="utf-8") as fh:
        fh.write("round\tt10_position_fixed\tt10_position_failed_first\tt10_status\n")
        for rnd in range(args.rounds):
            fx = all_runs[0]["fixed"][rnd]
            ff = all_runs[0]["failed-first"][rnd]
            fh.write(
                f"{rnd+1}\t{fx['order'].index('T10')+1}\t"
                f"{ff['order'].index('T10')+1}\t"
                f"{'FAIL' if 'T10' in ff['fail_set'] else 'PASS'}\n"
            )

    total = args.sweeps * args.rounds * 2
    print(f"[verify] sweeps={args.sweeps} rounds={args.rounds} strategy-runs={total}")
    print(f"[verify] per-test executions over 8 rounds x {args.sweeps} sweeps: "
          f"min={min(counts['failed-first'].values())} max={max(counts['failed-first'].values())}")
    if failures:
        for item in failures:
            print(f"[verify] FAIL {item}")
        raise SystemExit(1)
    print("[verify] ALL CHECKS PASSED")
    print(f"[verify] summary -> {summary_dir}")


if __name__ == "__main__":
    main()
