#!/usr/bin/env python3
"""gen_vectors.py — 独热多路译码器独立参考模型与测试向量生成。

独立性说明：
  - 本脚本按「地址在 MAPPED 掩码内则点亮对应位，否则全 0；en=0 一律全 0」的
    规格重新写一份 Python 参考（查表 + 位运算），不复用 Verilog RTL 的移位写法；
  - 输出向量行：<kind> <en> <addr> <sel_hex> <hit> <miss> <onehot0>
      kind = 3 → 3→8 译码器（MAPPED = 0b1011_0111，3 与 6 未映射）
      kind = 4 → 4→16 译码器（MAPPED = 0xf0ff，8..11 未映射）
  - Verilog TB 只负责读向量、驱动 DUT、逐位对拍，不内置期望表。

覆盖：
  - 全地址枚举 0..2^N-1 × en∈{0,1}（N=3 共 16 组，N=4 共 32 组，合计 48 组）
  - en=0 关闭：输出全 0，hit=0，miss=0，onehot0=1
  - en=1 已映射：独热输出 (1<<addr)，hit=1，miss=0，onehot0=1
  - en=1 未映射：默认分支输出全 0，hit=0，miss=1，onehot0=1（全 0 合法）
"""
import sys
from pathlib import Path

N3_MAPPED = 0b1011_0111   # bit3、bit6 未映射
N4_MAPPED = 0xF0FF        # bit8..bit11 未映射


def onehot0_py(vec):
    """全 0 或恰好一位为 1 → True。用 popcount 独立实现。"""
    return bin(vec).count("1") <= 1


def ref_decode(n, mapped, en, addr):
    """独立参考：返回 (sel, hit, miss, onehot0)。"""
    if en == 0:
        sel = 0
    elif (mapped >> addr) & 1:
        sel = 1 << addr
    else:
        sel = 0
    hit = 1 if sel != 0 else 0
    miss = 1 if (en == 1 and sel == 0) else 0
    oh0 = 1 if onehot0_py(sel) else 0
    return sel, hit, miss, oh0


def build_groups():
    groups = []
    for kind, n, mapped in ((3, 3, N3_MAPPED), (4, 4, N4_MAPPED)):
        out_w = 1 << n
        for en in (0, 1):
            for addr in range(out_w):
                sel, hit, miss, oh0 = ref_decode(n, mapped, en, addr)
                if en == 0:
                    tag = f"n{n}_en_off"
                elif hit:
                    tag = f"n{n}_en_on_mapped"
                else:
                    tag = f"n{n}_en_on_unmapped"
                groups.append((tag, kind, n, en, addr, sel, hit, miss, oh0))
    return groups


def main():
    out_path = Path(sys.argv[1] if len(sys.argv) > 1 else "vectors/onehot_decoder_vectors.txt")
    out_path.parent.mkdir(parents=True, exist_ok=True)

    rows = build_groups()
    lines = [
        "# onehot_multiway_decoder vectors (independent Python reference model)",
        "# format: <kind:3|4> <en> <addr_dec> <sel_hex> <hit> <miss> <onehot0>",
        "# kind=3: N=3 MAPPED=0b10110111; kind=4: N=4 MAPPED=0xf0ff",
    ]
    summary = {}
    for tag, kind, n, en, addr, sel, hit, miss, oh0 in rows:
        width = 2 if n == 3 else 4
        lines.append(f"{kind} {en} {addr} {sel:0{width}x} {hit} {miss} {oh0}")
        s = summary.setdefault(tag, {"vectors": 0, "mapped": 0, "unmapped": 0, "disabled": 0})
        s["vectors"] += 1
        if en == 0:
            s["disabled"] += 1
        elif hit:
            s["mapped"] += 1
        elif miss:
            s["unmapped"] += 1
        else:
            raise SystemExit(f"bad reference row: {tag} en={en} addr={addr}")

    out_path.write_text("\n".join(lines) + "\n", encoding="utf-8")

    total = len(rows)
    mapped = sum(s["mapped"] for s in summary.values())
    unmapped = sum(s["unmapped"] for s in summary.values())
    disabled = sum(s["disabled"] for s in summary.values())

    print(f"GEN_VECTOR_FILE {out_path}")
    for tag in sorted(summary):
        s = summary[tag]
        print(f"  group {tag}: vectors={s['vectors']} mapped={s['mapped']} "
              f"unmapped={s['unmapped']} disabled={s['disabled']}")
    print(f"GEN_TOTAL vectors={total} mapped={mapped} unmapped={unmapped} disabled={disabled}")
    if not (mapped > 0 and unmapped > 0 and disabled > 0):
        raise SystemExit("vector mix invalid")


if __name__ == "__main__":
    main()
