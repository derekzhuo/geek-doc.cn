"""valid/ready 流缓冲的队列记分板四组对照用例。

参考模型只认握手事实：driver 每看到一笔输入握手（s_valid && s_ready）
就把数据放进 collections.deque，monitor 每看到一笔输出握手就从队首
取出比对，首处不一致立即抛 AssertionError；测试结束再确认队列排空。

用例 1-3 在正常 DUT（FAULT_EN=0）上运行：连续流、输入气泡、下游反压，
逐包相等且参考队列最终为空。用例 4 只在故障 DUT（FAULT_EN=1）上运行，
第 8 笔输出（下标 7）被按位取反，记分板必须在首处不一致即失败；
expect_fail 默认把该反例计为通过，RAW_FAIL=1 时露出真实 FAIL。
"""
import os
import random
from collections import deque

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, ReadOnly, RisingEdge, Timer

PERIOD_NS = 10
EXPECT_BAD = os.environ.get("RAW_FAIL") != "1"
FAULT = bool(int(cocotb.top.FAULT_EN.value))


class RefScoreboard:
    """输入期望值入队、输出观测值出队比对的顺序参考模型。"""

    def __init__(self, log):
        self._log = log
        self._q = deque()
        self.checked = 0

    def expect(self, data):
        self._q.append(int(data))

    def actual(self, data):
        got = int(data)
        if not self._q:
            raise AssertionError(
                "output index %d got 0x%02x but reference queue is empty"
                % (self.checked, got)
            )
        expected = self._q.popleft()
        if got != expected:
            raise AssertionError(
                "first mismatch at output index %d: got 0x%02x expected 0x%02x"
                % (self.checked, got, expected)
            )
        self.checked += 1
        self._log.info(
            "match index=%d data=0x%02x queued=%d", self.checked - 1, got, len(self._q)
        )

    def remaining(self):
        return len(self._q)


async def reset_dut(dut):
    dut.rst_n.value = 0
    dut.s_valid.value = 0
    dut.s_data.value = 0
    dut.m_ready.value = 0
    await ClockCycles(dut.clk, 2)
    dut.rst_n.value = 1
    await FallingEdge(dut.clk)


async def drive_ready(dut, rng, ready_prob, always_on):
    while True:
        dut.m_ready.value = 1 if always_on else (1 if rng.random() < ready_prob else 0)
        await RisingEdge(dut.clk)


async def drive_stream(dut, items, valid_prob, rng, scoreboard):
    """按 valid/ready 握手发送；只有被对端接受的交易才登记期望值。"""
    accepted = 0
    for data in items:
        while rng.random() >= valid_prob:
            dut.s_valid.value = 0
            await FallingEdge(dut.clk)
        dut.s_data.value = data
        dut.s_valid.value = 1
        while True:
            await RisingEdge(dut.clk)
            await ReadOnly()
            if int(dut.s_ready.value) == 1:
                break
        scoreboard.expect(data)
        accepted += 1
        await FallingEdge(dut.clk)
    dut.s_valid.value = 0
    dut._log.info("driver done: accepted=%d", accepted)


async def monitor_stream(dut, scoreboard, expect_count):
    observed = 0
    while observed < expect_count:
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
        if int(dut.m_valid.value) == 1 and int(dut.m_ready.value) == 1:
            scoreboard.actual(dut.m_data.value)
            observed += 1
    dut._log.info("monitor done: observed=%d", observed)


async def run_case(dut, n_items, valid_prob, ready_prob, always_ready, seed, tag):
    rng = random.Random(seed)
    items = [rng.randrange(256) for _ in range(n_items)]
    scoreboard = RefScoreboard(dut._log)

    ready_task = cocotb.start_soon(
        drive_ready(dut, rng, ready_prob, always_ready)
    )
    driver_task = cocotb.start_soon(
        drive_stream(dut, items, valid_prob, random.Random(seed + 1), scoreboard)
    )
    monitor_task = cocotb.start_soon(
        monitor_stream(dut, scoreboard, n_items)
    )

    await monitor_task
    await driver_task
    ready_task.kill()

    await Timer(2 * PERIOD_NS, unit="ns")
    leftover = scoreboard.remaining()
    dut._log.info(
        "CASE %s: checked=%d leftover=%d", tag, scoreboard.checked, leftover
    )
    assert leftover == 0, (
        "scoreboard not drained: %d expected items never observed" % leftover
    )
    assert scoreboard.checked == n_items


@cocotb.test(skip=FAULT)
async def test_continuous_stream(dut):
    cocotb.start_soon(Clock(dut.clk, PERIOD_NS, unit="ns").start())
    await reset_dut(dut)
    await run_case(dut, 24, valid_prob=1.0, ready_prob=1.0,
                   always_ready=True, seed=101, tag="continuous")


@cocotb.test(skip=FAULT)
async def test_input_bubbles(dut):
    cocotb.start_soon(Clock(dut.clk, PERIOD_NS, unit="ns").start())
    await reset_dut(dut)
    await run_case(dut, 24, valid_prob=0.6, ready_prob=1.0,
                   always_ready=True, seed=202, tag="bubbles")


@cocotb.test(skip=FAULT)
async def test_backpressure(dut):
    cocotb.start_soon(Clock(dut.clk, PERIOD_NS, unit="ns").start())
    await reset_dut(dut)
    await run_case(dut, 32, valid_prob=0.9, ready_prob=0.5,
                   always_ready=False, seed=303, tag="backpressure")


@cocotb.test(skip=(not FAULT), expect_fail=EXPECT_BAD)
async def test_corruption_caught(dut):
    cocotb.start_soon(Clock(dut.clk, PERIOD_NS, unit="ns").start())
    await reset_dut(dut)
    # 连续流让第 8 笔（下标 7）的取反损坏稳定复现，记分板首处不一致即失败
    await run_case(dut, 16, valid_prob=1.0, ready_prob=1.0,
                   always_ready=True, seed=404, tag="corruption")
