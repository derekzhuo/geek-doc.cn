#!/usr/bin/env python3
"""确定性伪测试集：24 个带耗时梯度的测试，四类失败形态。

失败结果只由 (test_id, round) 决定，不含任何运行期变量，
保证固定顺序与失败优先两种策略面对完全相同的逐轮结果。
"""
import hashlib

N_TESTS = 24
STABLE_FAILS = ("T03", "T17")        # 稳定失败：每轮必挂
NEW_FAIL = "T10"                     # 新增失败：第 3 轮起开始挂
NEW_FAIL_FROM_ROUND = 3
FLAKY = ("T07", "T19")               # 间歇失败：按确定性哈希约 40% 轮次挂
FLAKY_RATE_PCT = 40
GAMMA = 0.5                          # 历史权重指数衰减系数
PRESEED_FAILS = 3                    # 稳定失败预灌的历史失败条数


def test_ids():
    return [f"T{i:02d}" for i in range(N_TESTS)]


def duration(tid):
    """人为耗时梯度，0.08~0.35 秒，确定性散布，便于体现排序差异。"""
    i = int(tid[1:])
    return round(0.08 + ((i * 37) % 7) * 0.045, 3)


def outcome(tid, rnd):
    """返回 FAIL / PASS，纯函数：只认测试 ID 与轮次。"""
    if tid in STABLE_FAILS:
        return "FAIL"
    if tid == NEW_FAIL and rnd >= NEW_FAIL_FROM_ROUND:
        return "FAIL"
    if tid in FLAKY:
        digest = hashlib.sha256(f"{tid}:{rnd}".encode()).hexdigest()
        return "FAIL" if int(digest, 16) % 100 < FLAKY_RATE_PCT else "PASS"
    return "PASS"
