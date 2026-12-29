#!/usr/bin/env python3
"""__syncthreads 屏障到达时刻表与共享内存可见性复算（模型/计算脚本，非 GPU 实测）。

用纯整数状态机复算 4 个 warp（每个 32 线程，共 128 线程）在线程块内的屏障行为：
  - 每个 warp 先写自己的 smem[i]，再在给定逻辑时刻到达 __syncthreads()；
  - 先到者进入 WAIT，计数达到「块内参与线程数」时闸门打开，放行并记录写后读可见性；
  - 反例模式支持指定「只有部分 warp 调用屏障」，用来复现计数永远凑不齐、闸门打不开。

输出里的 t0、t1… 是逻辑时刻刻度，不是纳秒、周期数或任何 GPU 实测耗时；
共享内存值 v0..v3 只是符号占位。本脚本不连接 GPU，也不产生性能数字。
"""
from __future__ import annotations

import argparse

WARPS = 4
THREADS_PER_WARP = 32
DEFAULT_ARRIVALS = [2, 3, 4, 6]  # W0..W3 到达屏障的逻辑时刻


def simulate(arrivals: list[int], participating: list[int], warps: int = WARPS,
             threads_per_warp: int = THREADS_PER_WARP) -> dict:
    """返回逐 warp 到达账、逐时刻闸门账与是否放行。"""
    if len(arrivals) != warps:
        raise ValueError(f"arrivals 需要 {warps} 个整数")
    if any(t < 0 for t in arrivals):
        raise ValueError("到达时刻不能为负")
    if any(w < 0 or w >= warps for w in participating):
        raise ValueError("participating 中的 warp 编号越界")

    total_threads = warps * threads_per_warp
    participating_threads = len(participating) * threads_per_warp
    # 同一 warp 内按逻辑时刻到达；参与屏障的 warp 在到达前 1 个逻辑时刻写共享内存
    write_tick = [max(0, arrivals[w] - 1) if w in participating else None for w in range(warps)]
    opened_at = max((arrivals[w] for w in participating), default=None)
    released = participating_threads == total_threads and bool(participating)

    rows = []
    for w in range(warps):
        is_caller = w in participating
        arrive = arrivals[w] if is_caller else None
        wait = (opened_at - arrive) if (is_caller and released and opened_at is not None) else None
        state = ("PASS" if released else "WAIT") if is_caller else "SKIP"
        rows.append({
            "warp": f"W{w}",
            "threads": f"T{w * threads_per_warp}–T{(w + 1) * threads_per_warp - 1}",
            "write_tick": write_tick[w],
            "arrive_tick": arrive,
            "wait_ticks": wait,
            "state": state,
            "smem": f"smem[{w}]",
        })

    max_tick = max(arrivals) + 1
    timeline = []
    for t in range(max_tick + 1):
        arrived_threads = sum(
            threads_per_warp for w in participating if arrivals[w] <= t
        )
        gate = "OPEN" if (released and opened_at is not None and t >= opened_at) else (
            "STUCK" if (not released and arrived_threads > 0) else "CLOSED"
        )
        written = [w for w in range(warps) if write_tick[w] is not None and write_tick[w] <= t]
        timeline.append({
            "t": t,
            "arrived": arrived_threads,
            "need": total_threads,
            "gate": gate,
            "written": written,
        })
    return {
        "rows": rows, "timeline": timeline, "released": released,
        "opened_at": opened_at, "total_threads": total_threads,
        "participating_threads": participating_threads,
    }


def main() -> None:
    parser = argparse.ArgumentParser(
        description="__syncthreads 屏障到达时刻表（模型/计算脚本，非 GPU 实测）"
    )
    parser.add_argument("--arrivals", default=",".join(map(str, DEFAULT_ARRIVALS)),
                        help="W0..W3 到达屏障的逻辑时刻，逗号分隔，默认 2,3,4,6")
    parser.add_argument("--participating", default="0,1,2,3",
                        help="调用屏障的 warp 编号，逗号分隔；缺省为全块 0,1,2,3")
    parser.add_argument("--threads-per-warp", type=int, default=THREADS_PER_WARP)
    args = parser.parse_args()

    arrivals = [int(x.strip()) for x in args.arrivals.split(",") if x.strip()]
    participating = [int(x.strip()) for x in args.participating.split(",") if x.strip()]

    sim = simulate(arrivals, participating, threads_per_warp=args.threads_per_warp)
    print("__syncthreads 屏障到达时刻表（模型/计算脚本，非 GPU 实测）")
    print(f"线程块：{WARPS} warp × {args.threads_per_warp} 线程 = {sim['total_threads']} 线程")
    print(f"调用屏障的 warp：{participating}（{sim['participating_threads']} 线程）")
    print("注意：t 为逻辑时刻刻度，不是纳秒/周期数；v0..v3 为符号占位值。")
    print()
    print("warp   线程范围        写共享内存  到达屏障  等待刻度  最终状态  单元")
    for r in sim["rows"]:
        write = f"t{r['write_tick']}" if r["write_tick"] is not None else "不写"
        arrive = f"t{r['arrive_tick']}" if r["arrive_tick"] is not None else "不调用"
        wait = str(r["wait_ticks"]) if r["wait_ticks"] is not None else "—"
        print(f"{r['warp']:<6} {r['threads']:<14}  {write:<9} {arrive:<7} {wait:<8} {r['state']:<8} {r['smem']}")
    print()
    print("时刻  已到达线程 / 块内线程  闸门状态  已写共享内存单元")
    for row in sim["timeline"]:
        written = ",".join(f"smem[{w}]" for w in row["written"]) or "无"
        print(f"t{row['t']:<4} {row['arrived']:>3} / {row['need']:<17} {row['gate']:<8} {written}")

    print()
    if sim["released"]:
        print(f"校验：PASS（闸门在 t{sim['opened_at']} 打开，屏障前 {sim['total_threads']} 线程写入对全块可见）")
    else:
        reached = max((r["arrived"] for r in sim["timeline"]), default=0)
        print(f"校验：FAIL（非均匀参与：计数最多 {reached}/{sim['total_threads']}，"
              f"闸门不会打开；官方口径为可能挂起或产生未定义行为）")
        raise SystemExit(1)


if __name__ == "__main__":
    main()
