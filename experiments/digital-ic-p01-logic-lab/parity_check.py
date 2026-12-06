#!/usr/bin/env python3
"""偶校验编码与检错边界（配套 D012：奇偶校验码怎样用 1 位抓住奇数个错）。

三个核心机制：
  编码：7 位数据做 XOR 归约得到 1 位偶校验位 p，使整个 8 位码字中
        1 的个数为偶数；p 不是任何一位数据的副本，而是全体数据位的冗余。
  检查：接收端对收到的 8 位再做一次 XOR 归约得校验子 s，
        s=1 表示偶校验约定被破坏，s=0 只表示奇偶方程仍然满足。
  边界：每翻转一位奇偶性切换一次，所以奇数个翻转必检出、
        偶数个非零翻转必漏检；s 不编码错误位置，奇偶校验只能检错不能纠错。

无参运行跑文章内置算例（无翻转/单错/双错/三错），可传入自定义 0/1 数据串
与翻转位置自行验证。纯标准库，Python 3.8+。
"""

import argparse


def xor_reduce(bits):
    """对 0/1 序列做 XOR 归约：1 的个数为奇数返回 1，偶数返回 0。"""
    result = 0
    for bit in bits:
        result ^= bit
    return result


def encode_even(data):
    """数据位列表 -> 偶校验码字列表（校验位追加在末尾）。"""
    parity = xor_reduce(data)
    return data + [parity]


def syndrome(bits):
    """接收码字 -> 校验子 s；s=1 报警，s=0 通过偶校验方程。"""
    return xor_reduce(bits)


def flip(bits, positions):
    """按 1 起算的位置列表翻转比特，返回新列表（不改原序列）。"""
    out = list(bits)
    for pos in positions:
        if pos < 1 or pos > len(out):
            raise ValueError(f"翻转位置 {pos} 超出码字长度 {len(out)}")
        out[pos - 1] ^= 1
    return out


def parse_bits(text):
    text = text.strip()
    if any(ch not in "01" for ch in text):
        raise ValueError("数据串只能包含 0 和 1")
    return [int(ch) for ch in text]


def _print_case(codeword, positions, labels):
    received = flip(codeword, positions)
    s = syndrome(received)
    ones = sum(received)
    name = labels.get(tuple(positions), "、".join(f"d{p}" for p in positions))
    flipped = "无" if not positions else "、".join(str(p) for p in positions)
    print(f"  {name}：翻转位置 {flipped}")
    print(f"    接收码字 {''.join(map(str, received))}，其中 1 的个数 {ones}，"
          f"校验子 s={s} -> {'检出错误' if s else '通过偶校验'}")
    return received, s


def main():
    parser = argparse.ArgumentParser(description="偶校验编码与检错边界演示")
    parser.add_argument("data", nargs="?", default="1011001",
                        help="数据位 0/1 串，默认文章算例 1011001")
    parser.add_argument("--flip", default="",
                        help="逗号分隔的 1 起算翻转位置，如 2 或 2,8")
    args = parser.parse_args()

    data = parse_bits(args.data)
    codeword = encode_even(data)
    print("偶校验：包括校验位在内，码字中 1 的个数必须为偶数")
    print("=" * 64)
    print(f"数据位 {''.join(map(str, data))}，其中 1 的个数 {sum(data)}")
    print(f"XOR 归约得校验位 p={xor_reduce(data)}，"
          f"发送码字 {''.join(map(str, codeword))}")
    print("=" * 64)

    if args.flip:
        positions = [int(x) for x in args.flip.split(",") if x]
        received, s = _print_case(codeword, positions, {})
        print("-" * 64)
        print("结论：s=1 只说明发生了奇数次翻转，不含错误位置；"
              "s=0 可能无错，也可能是偶数个翻转漏检。")
        return

    labels = {
        (): "发送码字，无翻转",
        (2,): "单比特错（d2）",
        (2, 8): "双比特错（d2、p）",
        (2, 5, 8): "三比特错（d2、d5、p）",
    }
    print("同一码字的四种独立错误情况：")
    results = []
    for positions in [(), (2,), (2, 8), (2, 5, 8)]:
        results.append(_print_case(codeword, positions, labels))
        print("-" * 64)

    assert syndrome(codeword) == 0
    assert results[1][1] == 1 and results[2][1] == 0 and results[3][1] == 1

    print("穷举验证：对 8 位码字注入全部 256 种错误图样")
    odd_detected = odd_missed = even_missed = even_detected = 0
    for pattern in range(1, 256):
        mask = [(i + 1) for i in range(8) if pattern & (1 << i)]
        s = syndrome(flip(codeword, mask))
        if len(mask) % 2:
            odd_detected += 1 if s else 0
            odd_missed += 0 if s else 1
        else:
            even_missed += 0 if s else 1
            even_detected += 1 if s else 0
    print(f"  奇数个翻转 {odd_detected} 种全部检出（漏检 {odd_missed}）")
    print(f"  偶数个非零翻转 {even_missed} 种全部漏检（检出 {even_detected}）")
    assert odd_missed == 0 and even_detected == 0
    print("结论：奇偶校验只回答奇偶约定是否被破坏，")
    print("      不能定位错误、不能纠错，也不证明 s=0 时传输绝对正确。")


if __name__ == "__main__":
    main()
