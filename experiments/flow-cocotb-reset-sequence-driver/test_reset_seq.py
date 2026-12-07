"""复位释放与驱动-采样事件顺序的三组对照用例。

用例 1：规范三阶段驱动（复位保持 -> 下降沿撤销复位 -> 沿后驱动、下一拍采样），预期 PASS。
用例 2：过早释放复位，没有任何时钟沿落在复位有效期内，同步复位从未生效，
        计数器停留在未定义态 X（需在全新 vvp 会话中用 COCOTB_TEST_FILTER 单独运行观察），
        expect_fail 标记，回归整体仍为绿。
用例 3：在 RisingEdge 同一拍驱动 en，沿后 1ns 探测本拍是否被采样，
        Icarus 下写事务落在该沿读-写阶段，RTL 本拍看到的仍是旧值，断言失败。

设环境变量 RAW_FAIL=1 可关闭 expect_fail，让两个阴性对照以真实 FAIL 收口，
用于保留未修饰的失败汇总日志。
"""
import os

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge, Timer
from cocotb.utils import get_sim_time

PERIOD_NS = 10
EXPECT_BAD = os.environ.get("RAW_FAIL") != "1"


def log(dut, msg):
    dut._log.info("[t=%6s ns] %s", get_sim_time(unit="ns"), msg)


async def start_clock(dut):
    cocotb.start_soon(Clock(dut.clk, PERIOD_NS, unit="ns").start())


async def golden_reset(dut):
    """规范复位：拉低后保持两个完整周期，再在下降沿撤销。"""
    dut.rst_n.value = 0
    dut.en.value = 0
    await ClockCycles(dut.clk, 2)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1
    log(dut, "reset deasserted on FallingEdge, rst_n=1")


@cocotb.test()
async def test_golden_three_phase(dut):
    await start_clock(dut)
    await golden_reset(dut)

    # 阶段三：先等一个上升沿对齐，再在下降沿驱动 en，下个上升沿才被 RTL 采样
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.en.value = 1
    log(dut, "en driven on FallingEdge, RTL will sample it at next RisingEdge")

    for expected in range(1, 5):
        await RisingEdge(dut.clk)
        await Timer(1, unit="ns")
        got = int(dut.count.value)
        log(dut, "sample count=%d (expected %d)" % (got, expected))
        assert got == expected, "count=%d expected %d" % (got, expected)


@cocotb.test(expect_fail=EXPECT_BAD)
async def test_early_reset_release_sees_x(dut):
    await start_clock(dut)
    dut.en.value = 0
    await RisingEdge(dut.clk)
    # 在两个上升沿之间插一个 2ns 的复位脉冲（沿后 1ns 拉低、保持 2ns 释放；
    # 全新会话里落在 1ns->3ns），脉冲不覆盖任何 posedge：同步复位等于没复位
    await Timer(1, unit="ns")
    dut.rst_n.value = 0
    await Timer(2, unit="ns")
    dut.rst_n.value = 1
    log(dut, "reset pulse sits between two posedges, sync reset never applied")

    await RisingEdge(dut.clk)
    await Timer(1, unit="ns")
    binstr = str(dut.count.value)
    log(dut, "count after pseudo-reset = 0b%s (expected 0b0000)" % binstr)
    assert dut.count.value == 0, "count=%s is not reset (undefined X)" % binstr


@cocotb.test(expect_fail=EXPECT_BAD)
async def test_same_edge_drive_race(dut):
    await start_clock(dut)
    await golden_reset(dut)

    # 危险写法：RisingEdge 返回的同一拍立刻驱动 en
    await RisingEdge(dut.clk)
    dut.en.value = 1
    log(dut, "en driven in the same timestep as RisingEdge (racy)")

    # 沿后 1ns 直接探测：本拍 RTL 是否采样到了新 en
    # 规范写法下这里应已计数到 1；竞争写法下写事务晚于本拍采样，count 仍为 0
    await Timer(1, unit="ns")
    got = int(dut.count.value)
    log(dut, "count 1ns after the drive edge = %d (expected 1)" % got)
    assert got == 1, "same-edge drive missed this cycle, count=%d expected 1" % got
