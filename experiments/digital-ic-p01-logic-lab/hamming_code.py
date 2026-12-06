#!/usr/bin/env python3
"""Hamming(7,4) 编码、校验子定位与单比特纠错（配套 D013：汉明码怎样定位出错的是哪一位）。

位置约定（1 到 7，从左到右，三组偶校验）：
  位置 1=p1, 2=p2, 3=d1, 4=p4, 5=d2, 6=d3, 7=d4
  p1 覆盖最低位为 1 的位置 1、3、5、7
  p2 覆盖中间位为 1 的位置 2、3、6、7
  p4 覆盖最高位为 1 的位置 4、5、6、7

三个核心机制：
  编码：4 位数据按位置表交错放入 3、5、6、7，三个校验位分别让本组异或为 0。
  定位：接收端重算三组偶校验得 s1、s2、s4，校验子 s4s2s1 的二进制值就是
        单比特翻转的位置号；校验位自身翻转同样能被定位。
  边界：最小汉明距离为 3，可纠任意单比特错；双比特错的校验子会指向第三个
        位置，盲目翻位反而把两个错扩成三个；校验子为 0 只表示三组方程满足，
        三比特错也可能让它回到 0，不能当作物理无错的证明。

无参运行跑文章内置算例（1011 编码、无错、位置 6 翻转、校验位翻转、
双比特误纠、三比特回到 000），可传入自定义 4 位数据与翻转位置自行验证。
纯标准库，Python 3.8+。
"""

import argparse

# 位置（1 起算） -> 该位置角色
ROLES = {1: "p1", 2: "p2", 3: "d1", 4: "p4", 5: "d2", 6: "d3", 7: "d4"}

# 三组偶校验覆盖的位置（校验位自己也在组内）
GROUP_S1 = (1, 3, 5, 7)
GROUP_S2 = (2, 3, 6, 7)
GROUP_S4 = (4, 5, 6, 7)


def xor_reduce(bits):
    """对 0/1 序列做 XOR 归约：1 的个数为奇数返回 1，偶数返回 0。"""
    result = 0
    for bit in bits:
        result ^= bit
    return result


def encode(data):
    """4 位数据 [d1, d2, d3, d4] -> 7 位 Hamming(7,4) 码字（位置 1 到 7）。"""
    if len(data) != 4 or any(b not in (0, 1) for b in data):
        raise ValueError("Hamming(7,4) 只接受 4 个 0/1 数据位")
    d1, d2, d3, d4 = data
    p1 = d1 ^ d2 ^ d4
    p2 = d1 ^ d3 ^ d4
    p4 = d2 ^ d3 ^ d4
    return [p1, p2, d1, p4, d2, d3, d4]


def syndrome(bits):
    """接收的 7 位码字 -> 校验子（s4s2s1 拼成的位置号，0 表示三组方程都满足）。"""
    if len(bits) != 7:
        raise ValueError("校验子只接受 7 位码字")
    s1 = xor_reduce([bits[p - 1] for p in GROUP_S1])
    s2 = xor_reduce([bits[p - 1] for p in GROUP_S2])
    s4 = xor_reduce([bits[p - 1] for p in GROUP_S4])
    return (s4 << 2) | (s2 << 1) | s1


def flip(bits, positions):
    """按 1 起算的位置列表翻转比特，返回新列表（不改原序列）。"""
    out = list(bits)
    for pos in positions:
        if pos < 1 or pos > len(out):
            raise ValueError(f"翻转位置 {pos} 超出码字长度 {len(out)}")
        out[pos - 1] ^= 1
    return out


def repair_single(bits):
    """单纠错译码：校验子非零就翻转对应位置，返回 (修复后码字, 校验子)。"""
    out = list(bits)
    syn = syndrome(out)
    if syn:
        out[syn - 1] ^= 1
    return out, syn


def decode_data(bits):
    """从合法（或已修复）码字的位置 3、5、6、7 取回 d1 到 d4。"""
    return [bits[2], bits[4], bits[5], bits[6]]


def parse_bits(text):
    text = text.strip()
    if any(ch not in "01" for ch in text):
        raise ValueError("数据串只能包含 0 和 1")
    return [int(ch) for ch in text]


def _show(title, received, expected):
    syn = syndrome(received)
    repaired, _ = repair_single(received)
    print(f"  {title}")
    print(f"    接收码字 {''.join(map(str, received))}，校验子 s4s2s1={syn:03b}（十进制 {syn}）")
    if syn == 0:
        print("    三组偶校验方程全部满足，译码器不修改任何位")
    else:
        print(f"    单纠错译码器翻转位置 {syn}（{ROLES[syn]}），得到 {''.join(map(str, repaired))}")
    mismatch = sum(a != b for a, b in zip(repaired, expected))
    print(f"    修复结果与原码字差异 {mismatch} 位"
          + ("" if mismatch == 0 else "  <- 注意：非单错场景下这是误纠"))
    return syn, mismatch


def main():
    parser = argparse.ArgumentParser(description="Hamming(7,4) 编码与纠错边界演示")
    parser.add_argument("data", nargs="?", default="1011",
                        help="4 位数据 0/1 串，默认文章算例 1011")
    parser.add_argument("--flip", default="",
                        help="逗号分隔的 1 起算翻转位置，如 6 或 3,5")
    args = parser.parse_args()

    data = parse_bits(args.data)
    codeword = encode(data)
    print("Hamming(7,4)：位置 1/2/4 放校验位 p1/p2/p4，位置 3/5/6/7 放数据")
    print("=" * 68)
    print(f"数据 d1d2d3d4 = {''.join(map(str, data))}")
    d1, d2, d3, d4 = data
    print(f"p1 = d1^d2^d4 = {d1}^{d2}^{d4} = {d1 ^ d2 ^ d4}")
    print(f"p2 = d1^d3^d4 = {d1}^{d3}^{d4} = {d1 ^ d3 ^ d4}")
    print(f"p4 = d2^d3^d4 = {d2}^{d3}^{d4} = {d2 ^ d3 ^ d4}")
    print(f"发送码字（位置 1 到 7）：{''.join(map(str, codeword))}")
    assert syndrome(codeword) == 0
    print("=" * 68)

    if args.flip:
        positions = [int(x) for x in args.flip.split(",") if x]
        received = flip(codeword, positions)
        _show(f"自定义翻转位置 {positions}", received, codeword)
        return

    print("同一码字的六种独立情况：")
    cases = [
        ("无翻转（对照）", []),
        ("单比特错：位置 6（d3）1 翻成 0", [6]),
        ("校验位自身错：位置 2（p2）翻转", [2]),
        ("双比特错：位置 3 和位置 5 同时翻转", [3, 5]),
        ("三比特错：位置 1、2、3 同时翻转", [1, 2, 3]),
    ]
    for title, positions in cases:
        _show(title, flip(codeword, positions), codeword)
        print("-" * 68)

    print("穷举验证：16 种数据 × 7 个单比特翻转，单纠错必须全部还原")
    total = repaired_ok = 0
    for value in range(16):
        original = encode([(value >> 3) & 1, (value >> 2) & 1,
                           (value >> 1) & 1, value & 1])
        for pos in range(1, 8):
            total += 1
            fixed, syn = repair_single(flip(original, [pos]))
            assert syn == pos and fixed == original
            repaired_ok += 1
    print(f"  {repaired_ok}/{total} 个单错全部定位并修复，取回数据与发送端一致")

    print("双比特错验证：21 种双翻转组合经单纠错后无一等于原码字")
    double_cases = mis_corrected = 0
    for i in range(1, 8):
        for j in range(i + 1, 8):
            double_cases += 1
            fixed, _ = repair_single(flip(codeword, [i, j]))
            if fixed != codeword:
                mis_corrected += 1
    print(f"  {mis_corrected}/{double_cases} 被误纠（两个错扩成三个），"
          "基本 Hamming(7,4) 不能识别双错")
    assert mis_corrected == double_cases
    print("结论：校验子是位置号不是报警计数；非零校验子只在至多一位翻转的")
    print("      前提下才可解释为待修复位置，区分单错与双错需要 SECDED。")


if __name__ == "__main__":
    main()
