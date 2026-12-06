#!/usr/bin/env python3
"""P01 逻辑实验包自校验：纯标准库，python3 tests/test_check.py 一键回归。"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import base_convert
import bcd_decimal
import binary_add
import gray_reflection
import gray_sampling
import hamming_code
import overflow_carry
import parity_check
import quantize
import sign_extend
import signed_codes


def test_quantize():
    assert quantize.decide(0.3) == "0"
    assert quantize.decide(2.9) == "1"
    assert quantize.decide(1.2) == "X"
    assert quantize.decide(quantize.VIL) == "0"
    assert quantize.decide(quantize.VIH) == "1"


def test_base_convert():
    assert base_convert.to_base(200, 2) == "11001000"
    assert base_convert.to_base(200, 16) == "C8"
    assert base_convert.to_base(0, 2) == "0"
    terms, total = base_convert.weight_expansion("11001000")
    assert total == 200 and terms[0] == "1×2^7=128"
    assert [remainder for _, remainder in base_convert.divide_steps(200, 2)] == [0, 0, 0, 1, 0, 0, 1, 1]


def test_binary_add():
    for a, b in [(0, 0), (5, 3), (255, 1), (12, 7)]:
        bits, _ = binary_add.bit_add(a, b)
        result = sum(bit << i for i, bit in enumerate(bits))
        assert result == a + b


def test_signed_codes():
    assert signed_codes.sign_magnitude(-1, 8) == "10000001"
    assert signed_codes.ones_complement(-1, 8) == "11111110"
    assert signed_codes.twos_complement(-1, 8) == "11111111"
    assert signed_codes.twos_complement(-128, 8) == "10000000"
    result, carry = signed_codes.add_modulo(5, -3, 8)  # 5 - 3
    assert result == 2 and carry == 1


def test_sign_extend():
    extended = sign_extend.sign_extend(-5, 8, 16)
    assert format(extended, "016b") == "1111111111111011"
    assert sign_extend.as_signed(extended, 16) == -5
    assert sign_extend.sign_extend(5, 8, 32) == 5
    assert sign_extend.zero_extend_wrong(-5, 8, 16) == 0xFB  # 错误补 0 得到 251


def test_overflow_carry():
    # 7+1：只溢出（正+正变负），无进位
    _, carry, overflow, *_ = overflow_carry.add_with_flags(7, 1, 4)
    assert (carry, overflow) == (0, 1)
    # 8+15：-8 + -1，进位且溢出
    _, carry, overflow, sa, sb, sr = overflow_carry.add_with_flags(8, 15, 4)
    assert (carry, overflow) == (1, 1) and (sa, sb, sr) == (-8, -1, 7)
    # 15+15：-1 + -1 = -2，只进位不溢出
    _, carry, overflow, *_ = overflow_carry.add_with_flags(15, 15, 4)
    assert (carry, overflow) == (1, 0)
    # 2+3：正常，两个标志都没有
    _, carry, overflow, *_ = overflow_carry.add_with_flags(2, 3, 4)
    assert (carry, overflow) == (0, 0)


def test_bcd_decimal():
    # 编码：每位十进制数字独占 4 位
    assert bcd_decimal.to_bcd(0) == "0000"
    assert bcd_decimal.to_bcd(9) == "1001"
    assert bcd_decimal.to_bcd(42) == "01000010"
    assert bcd_decimal.from_bcd("01000010") == 42
    # 1010~1111 是非法 BCD 码组，解码必须拒绝
    for bad in ("1010", "1100", "1111"):
        try:
            bcd_decimal.from_bcd(bad)
            raise AssertionError(f"{bad} 不应被当作合法 BCD 码")
        except ValueError:
            pass

    # 单位加法：5+3 在 0~9 内，不修正
    ok = bcd_decimal.add_nibble(5, 3)
    assert (ok["digit"], ok["carry"], ok["corrected"]) == (8, 0, False)
    # 分支一：8+5=13 落在 10~15，无二进制进位但码组非法，加 6 修正
    branch_a = bcd_decimal.add_nibble(8, 5)
    assert branch_a["corrected"] and branch_a["raw"] == 13
    assert (branch_a["digit"], branch_a["carry"]) == (3, 1)
    # 分支二：9+9=18 本身产生二进制进位，同样加 6
    branch_b = bcd_decimal.add_nibble(9, 9)
    assert branch_b["corrected"] and branch_b["raw"] == 18
    assert (branch_b["digit"], branch_b["carry"]) == (8, 1)

    # 多位数进位传播：个位、十位连续修正，最高位再进 1
    result, steps = bcd_decimal.bcd_add(75, 86)
    assert result == 161
    assert [s["corrected"] for s in steps] == [True, True]
    assert steps[-1]["carry"] == 1

    # 与普通整数加法对拍一组随机形态的取值
    for a, b in [(0, 0), (9, 1), (99, 1), (123, 456), (999, 999)]:
        got, _ = bcd_decimal.bcd_add(a, b)
        assert got == a + b


def test_gray_reflection():
    # 反射构造的前三层手算结果
    assert gray_reflection.reflected_gray(1) == ["0", "1"]
    assert gray_reflection.reflected_gray(2) == ["00", "01", "11", "10"]
    assert gray_reflection.reflected_gray(3) == [
        "000", "001", "011", "010", "110", "111", "101", "100"]

    # n=1..8：反射构造与异或公式 g = b ^ (b>>1) 给出同一序列，
    # 且任意循环相邻对（含首尾）汉明距离恰为 1
    for width in range(1, 9):
        reflected = gray_reflection.reflected_gray(width)
        assert reflected == gray_reflection.xor_gray(width)
        assert len(set(reflected)) == 1 << width
        assert gray_reflection.adjacent_distances(reflected) == [1] * (1 << width)

    # 翻转统计：格雷码每步恒为 1 位；二进制含首尾循环的总量可手算
    gray3 = gray_reflection.gray_flip_stats(3)
    assert (gray3["total"], gray3["average"], gray3["worst"]) == (8, 1.0, 1)
    bin3 = gray_reflection.binary_flip_stats(3)
    assert (bin3["total"], bin3["worst"]) == (14, 3)
    bin4 = gray_reflection.binary_flip_stats(4)
    assert (bin4["total"], bin4["average"], bin4["worst"]) == (30, 30 / 16, 4)
    gray4 = gray_reflection.gray_flip_stats(4)
    assert (gray4["total"], gray4["average"]) == (16, 1.0)


def test_gray_sampling():
    # 0011 -> 0100 同时翻三位，逐位到达时会拼出第三种合法码字。
    assert gray_sampling.changed_bits(0b0011, 0b0100) == [0, 1, 2]
    delays = [1.0, 2.0, 3.0, 4.0]
    observed = [gray_sampling.sample_with_skew(0b0011, 0b0100, delays, t)
                for t in (0.5, 1.5, 2.5, 3.5)]
    assert observed == [3, 2, 0, 4]
    assert 0 not in (3, 4)

    # 同一计数步的格雷码只翻 bit2，任意采样点只可能是旧码或新码。
    gray_old, gray_new = gray_sampling.gray_encode(3), gray_sampling.gray_encode(4)
    assert (gray_old, gray_new) == (0b0010, 0b0110)
    assert gray_sampling.changed_bits(gray_old, gray_new) == [2]
    for sample_time in (0.0, 1.5, 2.5, 3.0, 4.0):
        assert gray_sampling.sample_with_skew(
            gray_old, gray_new, delays, sample_time) in (gray_old, gray_new)

    # 单比特性质只覆盖连续计数，不是任意多位数据的安全传输机制。
    assert gray_sampling.changed_bits(
        gray_sampling.gray_encode(0), gray_sampling.gray_encode(2)) == [0, 1]
    for width in range(1, 9):
        modulus = 1 << width
        for value in range(modulus):
            changes = gray_sampling.changed_bits(
                gray_sampling.gray_encode(value),
                gray_sampling.gray_encode((value + 1) % modulus))
            assert len(changes) == 1

    assert gray_sampling.changed_bits(
        gray_sampling.gray_encode(9), gray_sampling.gray_encode(0)) == [0, 2, 3]


def test_parity_check():
    # 1011001 有四个 1，偶校验位 p=0，码字 10110010
    data = [1, 0, 1, 1, 0, 0, 1]
    codeword = parity_check.encode_even(data)
    assert codeword == [1, 0, 1, 1, 0, 0, 1, 0]
    assert parity_check.xor_reduce(codeword) == 0

    # 文章四算例：无翻转/单错/双错/三错的校验子依次为 0、1、0、1
    assert parity_check.syndrome(parity_check.flip(codeword, [])) == 0
    assert parity_check.syndrome(parity_check.flip(codeword, [2])) == 1
    assert parity_check.syndrome(parity_check.flip(codeword, [2, 8])) == 0
    assert parity_check.syndrome(parity_check.flip(codeword, [2, 5, 8])) == 1

    # 穷举全部非零错误图样：奇数翻转必检出，偶数非零翻转必漏检
    for pattern in range(1, 1 << len(codeword)):
        mask = [i + 1 for i in range(len(codeword)) if pattern & (1 << i)]
        s = parity_check.syndrome(parity_check.flip(codeword, mask))
        if len(mask) % 2:
            assert s == 1
        else:
            assert s == 0

    # 自定义入口：字符串解析与位置越界保护
    assert parity_check.parse_bits("1010") == [1, 0, 1, 0]
    try:
        parity_check.flip(codeword, [9])
        raise AssertionError("越界位置应被拒绝")
    except ValueError:
        pass


def test_hamming_code():
    # 1011 编码：p1=0, p2=1, p4=0，码字 0110011，合法码字校验子为 0
    codeword = hamming_code.encode([1, 0, 1, 1])
    assert codeword == [0, 1, 1, 0, 0, 1, 1]
    assert hamming_code.syndrome(codeword) == 0
    assert hamming_code.decode_data(codeword) == [1, 0, 1, 1]

    # 文章算例：位置 6（d3）翻转，校验子 110=6，修复后还原
    received = hamming_code.flip(codeword, [6])
    assert received == [0, 1, 1, 0, 0, 0, 1]
    assert hamming_code.syndrome(received) == 6
    repaired, syn = hamming_code.repair_single(received)
    assert syn == 6 and repaired == codeword

    # 校验位自身翻转（位置 2，p2）同样能被定位修复
    repaired, syn = hamming_code.repair_single(hamming_code.flip(codeword, [2]))
    assert syn == 2 and repaired == codeword

    # 双比特错（位置 3、5）的校验子指向位置 6，盲目修复后与原码字差 3 位
    double = hamming_code.flip(codeword, [3, 5])
    assert hamming_code.syndrome(double) == 6
    miscorrected, _ = hamming_code.repair_single(double)
    assert sum(a != b for a, b in zip(miscorrected, codeword)) == 3

    # 三比特错（位置 1、2、3）校验子回到 000，但物理上与原码字差 3 位
    triple = hamming_code.flip(codeword, [1, 2, 3])
    assert hamming_code.syndrome(triple) == 0
    assert triple != codeword

    # 穷举 16 种数据 × 7 个单错位置，单纠错必须全部还原并取回原数据
    for value in range(16):
        original = hamming_code.encode([(value >> 3) & 1, (value >> 2) & 1,
                                        (value >> 1) & 1, value & 1])
        for pos in range(1, 8):
            fixed, syn = hamming_code.repair_single(hamming_code.flip(original, [pos]))
            assert syn == pos and fixed == original
            assert hamming_code.decode_data(fixed) == hamming_code.decode_data(original)

    # 21 种双翻转组合经单纠错后无一等于原码字
    for i in range(1, 8):
        for j in range(i + 1, 8):
            fixed, _ = hamming_code.repair_single(hamming_code.flip(codeword, [i, j]))
            assert fixed != codeword

    # 输入保护与字符串解析
    try:
        hamming_code.encode([1, 0, 1])
        raise AssertionError("非 4 位数据应被拒绝")
    except ValueError:
        pass
    assert hamming_code.parse_bits("0110011") == [0, 1, 1, 0, 0, 1, 1]


def main():
    tests = [obj for name, obj in sorted(globals().items()) if name.startswith("test_")]
    for test in tests:
        test()
        print(f"PASS {test.__name__}")
    print(f"\nRESULT: PASS {len(tests)}/{len(tests)}")


if __name__ == "__main__":
    main()
