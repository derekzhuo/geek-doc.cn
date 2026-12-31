#!/usr/bin/env python3
"""float4 向量化访存的指令数与 32B sector / 128B 行请求计数（模型/计算脚本，非 GPU 实测）。

一个 warp（32 个线程）读取 512 字节（128 个 float）时，按「每条加载指令覆盖哪些
32 字节 sector、哪些 128 字节缓存行」做确定性整数计数，用来核对：
  - 标量合并基线（4 轮 ld.global.f32，每轮 128B）与 float4（1 条 ld.global.v4.f32）
    在指令数、行请求数、sector 请求数上的差别；
  - 为什么 16 字节对齐 + 连续地址是向量化成立的前提；
  - 起始地址落在 128B 行中间、跨步访问、非对齐指针分别会让计数怎么变。

计数定义（纯模型口径，不等同于某个 GPU 硬件性能计数器的精确定义）：
  - sector_reqs：逐条指令求「该指令 32 个线程地址覆盖的不同 32B sector 数」再求和；
  - line_reqs  ：逐条指令求「该指令覆盖的不同 128B 行号数」再求和；
  - unique_sectors：整个访问序列覆盖的不同 32B sector 总数（下界由 512B / 32B 决定）。

用法：
  python3 vectorized_load_sector_count.py
  python3 vectorized_load_sector_count.py --json

输出是确定性整数表与断言，不含延迟、带宽、占用率等任何 GPU 实测数字。
"""
from __future__ import annotations

import argparse
import json

THREADS = 32
FLOAT_BYTES = 4
VEC_FLOATS = 4
VEC_BYTES = VEC_FLOATS * FLOAT_BYTES  # 16
SECTOR_BYTES = 32
LINE_BYTES = 128
TOTAL_BYTES = 512  # 32 线程 × float4 = 128 个 float


def sectors_of(addr: int, width: int) -> set[int]:
    """一次访问 [addr, addr+width) 覆盖的 32B sector 编号集合。"""
    return set(range(addr // SECTOR_BYTES, (addr + width - 1) // SECTOR_BYTES + 1))


def lines_of(addr: int, width: int) -> set[int]:
    """一次访问 [addr, addr+width) 覆盖的 128B 行编号集合。"""
    return set(range(addr // LINE_BYTES, (addr + width - 1) // LINE_BYTES + 1))


def count_warp(rounds: list[tuple[int, int, int]]) -> dict:
    """rounds: [(每线程地址, 每线程访问字节数, 该线程是否按 16B 对齐要求访问), ...]
    每一项代表整条 warp 加载指令：32 个线程同时给出各自的地址。
    """
    instrs = len(rounds)
    sector_reqs = 0
    line_reqs = 0
    all_sectors: set[int] = set()
    all_lines: set[int] = set()
    aligned = True
    for addr_tid, width, need16 in rounds:
        addr0 = addr_tid(0) if callable(addr_tid) else addr_tid
        if need16 and addr0 % VEC_BYTES != 0:
            aligned = False
        sec: set[int] = set()
        lin: set[int] = set()
        for tid in range(THREADS):
            addr = addr_tid(tid) if callable(addr_tid) else addr_tid + tid * width
            sec |= sectors_of(addr, width)
            lin |= lines_of(addr, width)
        sector_reqs += len(sec)
        line_reqs += len(lin)
        all_sectors |= sec
        all_lines |= lin
    return {
        "instrs": instrs,
        "sector_reqs": sector_reqs,
        "line_reqs": line_reqs,
        "unique_sectors": len(all_sectors),
        "unique_lines": len(all_lines),
        "aligned": aligned,
    }


def degraded_scalar_rounds(base: int, stride_floats: int) -> list[tuple[object, int, int]]:
    """float4 指针未 16B 对齐时，编译器无法发 .v4 指令，退回 4 条 4B 标量加载。"""
    rounds = []
    for k in range(VEC_FLOATS):
        # 每线程读 base + 4*(stride_floats*tid + k)，warp 内地址按 tid 连续或跨步
        rounds.append((lambda tid, k=k: base + FLOAT_BYTES * (stride_floats * tid + k),
                       FLOAT_BYTES, 0))
    return rounds


def build_cases() -> list[dict]:
    cases: list[dict] = []

    # 1) 标量合并基线：4 轮，每轮 32 线程读连续 32 个 float（128B = 4 sector）
    cases.append({
        "name": "scalar_coalesced",
        "desc": "标量合并：4 轮 a[tid + 32*k]",
        "rounds": [(lambda tid, k=k: FLOAT_BYTES * (tid + THREADS * k), FLOAT_BYTES, 0)
                   for k in range(VEC_FLOATS)],
        "expect": {"instrs": 4, "sector_reqs": 16, "line_reqs": 4,
                   "unique_sectors": 16, "unique_lines": 4, "aligned": True},
    })

    # 2) float4 连续且 16B 对齐：一条指令覆盖 512B = 4 行 × 4 sector
    cases.append({
        "name": "float4_contiguous",
        "desc": "float4 连续：base=0，v[tid]",
        "rounds": [(0, VEC_BYTES, 1)],
        "expect": {"instrs": 1, "sector_reqs": 16, "line_reqs": 4,
                   "unique_sectors": 16, "unique_lines": 4, "aligned": True},
    })

    # 3) 标量但下标按 4 跨步：每轮 32 线程散在 16 个 sector，4 轮共 64 个 sector 请求
    cases.append({
        "name": "scalar_stride4",
        "desc": "标量跨步 4：4 轮 a[4*tid + k]",
        "rounds": [(lambda tid, k=k: FLOAT_BYTES * (VEC_FLOATS * tid + k), FLOAT_BYTES, 0)
                   for k in range(VEC_FLOATS)],
        "expect": {"instrs": 4, "sector_reqs": 64, "line_reqs": 16,
                   "unique_sectors": 16, "unique_lines": 4, "aligned": True},
    })

    # 4) float4 指针错位 4B：无法发 128 位加载，退回 4 条标量加载，sector 请求暴涨
    cases.append({
        "name": "float4_unaligned_4B",
        "desc": "float4 首地址 4B（非 16B 对齐）→ 退化标量",
        "rounds": degraded_scalar_rounds(4, VEC_FLOATS),
        "ptr_aligned": False,  # 向量化前提不成立；退化后的 4B 标量加载本身仍各自 4B 对齐
        "expect": {"instrs": 4, "sector_reqs": 65, "line_reqs": 17,
                   "unique_sectors": 17, "unique_lines": 5, "aligned": False},
    })

    # 5) 16B 对齐但起点在 128B 行中间：仍是一条 .v4 指令，但跨 5 行、17 个 sector
    cases.append({
        "name": "float4_aligned_cross_line",
        "desc": "float4 对齐起点 base=112B（跨 128B 行边界）",
        "rounds": [(112, VEC_BYTES, 1)],
        "expect": {"instrs": 1, "sector_reqs": 17, "line_reqs": 5,
                   "unique_sectors": 17, "unique_lines": 5, "aligned": True},
    })

    # 6) 128B 行对齐起点：一条 .v4 指令正好落在 4 条 128B 行内
    cases.append({
        "name": "float4_line_aligned",
        "desc": "float4 起点 base=128B（16B 且 128B 行对齐）",
        "rounds": [(128, VEC_BYTES, 1)],
        "expect": {"instrs": 1, "sector_reqs": 16, "line_reqs": 4,
                   "unique_sectors": 16, "unique_lines": 4, "aligned": True},
    })

    # 7) float4 地址跨步 32B：对齐成立但不连续，每线程 16B 各占 2 个 sector
    cases.append({
        "name": "float4_stride32B",
        "desc": "float4 跨步 32B：base + 32*tid（对齐但不连续）",
        "rounds": [(lambda tid: 32 * tid, VEC_BYTES, 1)],
        "expect": {"instrs": 1, "sector_reqs": 32, "line_reqs": 8,
                   "unique_sectors": 32, "unique_lines": 8, "aligned": True},
    })

    for case in cases:
        case["stat"] = count_warp(case["rounds"])
        if "ptr_aligned" in case:
            case["stat"]["aligned"] = case["ptr_aligned"]
        for key, want in case["expect"].items():
            got = case["stat"][key]
            assert got == want, f"{case['name']} {key}: 期望 {want}，实得 {got}"
    return cases


def main() -> None:
    ap = argparse.ArgumentParser(description="float4 向量化访存 sector/行请求计数模型")
    ap.add_argument("--json", action="store_true", help="以 JSON 输出结果")
    args = ap.parse_args()

    cases = build_cases()
    if args.json:
        print(json.dumps([{"name": c["name"], "desc": c["desc"], **c["stat"]} for c in cases],
                         ensure_ascii=False, indent=2))
        return

    print(f"模型口径：warp={THREADS} 线程，float={FLOAT_BYTES}B，float4={VEC_BYTES}B，"
          f"sector={SECTOR_BYTES}B，行={LINE_BYTES}B，读取总量={TOTAL_BYTES}B")
    print("场景                              对齐    指令  行请求  sector请求  覆盖行  覆盖sector")
    for c in cases:
        s = c["stat"]
        print(f"{c['desc']:<32} {'是' if s['aligned'] else '否':<5} "
              f"{s['instrs']:>4}  {s['line_reqs']:>6}  {s['sector_reqs']:>9}  "
              f"{s['unique_lines']:>6}  {s['unique_sectors']:>10}")
    print("断言：PASS（7 组用例全部与期望一致；这是模型/计算脚本，非 GPU 实测）")


if __name__ == "__main__":
    main()
