#!/usr/bin/env python3
"""Warp shuffle 五步蝶形规约的状态表复算脚本（模型/计算脚本，非 GPU 实测）。

按 CUDA `__shfl_down_sync(membermask, value, delta, width=32)` 的公开语义，
用纯 Python 逐帧复算 32 个 lane 的部分和如何收缩到 lane 0：
  - 只有 membermask 中的 lane 参与本步交换；
  - 对参与 lane i，源 lane 为 i + delta；仅当源 lane 也在 membermask 内且 < width 时
    才把源值加到本 lane 上，否则本 lane 保留原值；
  - 每步之后活跃（仍在累积贡献的）lane 数减半。

用法：
  python3 warp_shuffle_reduce.py
  python3 warp_shuffle_reduce.py --mask 0x0000ffff
  python3 warp_shuffle_reduce.py --offsets 8,4,2,1

输出是确定性整数表，用来核对“5 步够不够、掩码写错会少算谁”，
不代表任何 GPU 上的执行耗时、带宽或占用率。
"""
from __future__ import annotations

import argparse

WIDTH = 32
FULL_MASK = 0xFFFFFFFF
DEFAULT_OFFSETS = [16, 8, 4, 2, 1]


def shfl_down_sync(vals: list[int], mask: int, delta: int, width: int = WIDTH) -> list[int]:
    """返回本步之后各 lane 持有的部分和（模型语义，非设备执行）。"""
    out = list(vals)
    for lane in range(width):
        if not (mask & (1 << lane)):
            continue  # 不在 membermask 的 lane 不参与本步
        src = lane + delta
        if src < width and (mask & (1 << src)):
            out[lane] = vals[lane] + vals[src]
    return out


def run(offsets: list[int], mask: int, init: list[int] | None = None) -> tuple[list[dict], int, int]:
    vals = list(init) if init is not None else [lane + 1 for lane in range(WIDTH)]
    expected = sum(vals)
    frames: list[dict] = []
    for step, delta in enumerate(offsets, start=1):
        before = list(vals)
        vals = shfl_down_sync(vals, mask, delta)
        # 掩码 lane 恒为 membermask 中的数量（全集 32 时每步都执行同一条指令）；
        # 活跃部分和槽位 = 本步之后仍需继续向 lane 0 汇总的独立部分和数量，
        # 每步折半：32 → 16 → 8 → 4 → 2 → 1（末步只剩 lane 0 持有全 warp 结果）。
        mask_lanes = mask.bit_count()
        active_slots = max(1, WIDTH // (2 ** step))
        changed = [lane for lane in range(WIDTH) if vals[lane] != before[lane]]
        frames.append({
            "step": step,
            "offset": delta,
            "mask_lanes": mask_lanes,
            "active_slots": active_slots,
            "changed": len(changed),
            "lane0": vals[0],
            "vals": list(vals),
        })
    return frames, vals[0], expected


def fmt_vals(vals: list[int], limit: int = 8) -> str:
    head = ", ".join(str(v) for v in vals[:limit])
    return f"[{head}, ...]" if len(vals) > limit else f"[{head}]"


def main() -> None:
    parser = argparse.ArgumentParser(description="warp shuffle 五步蝶形规约状态表（模型/计算脚本，非 GPU 实测）")
    parser.add_argument("--mask", type=lambda s: int(s, 0), default=FULL_MASK, help="membermask，默认 0xffffffff")
    parser.add_argument("--offsets", default=",".join(map(str, DEFAULT_OFFSETS)), help="逗号分隔的 delta 序列")
    parser.add_argument("--init", default="", help="可选：32 个逗号分隔的 lane 初值")
    args = parser.parse_args()

    offsets = [int(x.strip()) for x in args.offsets.split(",") if x.strip()]
    init = [int(x.strip()) for x in args.init.split(",") if x.strip()] if args.init else None
    if init is not None and len(init) != WIDTH:
        parser.error(f"--init 恰好需要 {WIDTH} 个整数")

    print("warp shuffle 规约状态表（模型/计算脚本，非 GPU 实测）")
    print(f"width={WIDTH}, membermask=0x{args.mask:08x}, offsets={offsets}")
    print("初值：lane i = " + ("i + 1" if init is None else "用户给定"))
    print("步   delta  掩码 lane  活跃部分和  值变化 lane  lane 0 部分和   lane 0..7 当前值")
    frames, lane0, expected = run(offsets, args.mask, init)
    for f in frames:
        print(f"{f['step']:>2}   {f['offset']:>5}   {f['mask_lanes']:>9}   {f['active_slots']:>10}   "
              f"{f['changed']:>11}   {f['lane0']:>11}   {fmt_vals(f['vals'])}")

    print(f"期望总和（32 个 lane 累加）= {expected}")
    print(f"lane 0 实际结果           = {lane0}")
    ok = lane0 == expected
    print(f"校验：{'PASS' if ok else 'FAIL（掩码或 offset 序列不完整，lane 0 少了未参与 lane 的贡献）'}")
    if not ok:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
